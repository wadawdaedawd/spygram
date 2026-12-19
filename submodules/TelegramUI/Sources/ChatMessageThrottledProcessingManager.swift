import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore

final class ChatMessageThrottledProcessingManager {
    private let queue = Queue.mainQueue()
    
    private let delay: Double
    private let submitInterval: Double?
    
    var process: ((Set<EngineMessageAndThreadId>) -> Void)?
    
    private var timer: SwiftSignalKit.Timer?
    private var processedList: [(EngineMessageAndThreadId, Double)] = []
    private var processed: [EngineMessageAndThreadId: Double] = [:]
    private var buffer = Set<EngineMessageAndThreadId>()
    
    init(delay: Double = 1.0, submitInterval: Double? = nil) {
        self.delay = delay
        self.submitInterval = submitInterval
    }
    
    func setProcess(process: @escaping (Set<EngineMessageAndThreadId>) -> Void) {
        self.queue.async {
            self.process = process
        }
    }
    
    func add(_ messageIds: [EngineMessageAndThreadId]) {
        guard !messageIds.isEmpty else {
            return
        }
        self.queue.async { [weak self] in
            guard let self else {
                return
            }

            // With a zero interval only the pending batch needs deduplication.
            if self.submitInterval == 0.0 {
                self.buffer.formUnion(messageIds)
            } else {
                let timestamp = CFAbsoluteTimeGetCurrent()
                for id in messageIds {
                    if let previous = self.processed[id] {
                        guard let interval = self.submitInterval, timestamp - previous >= interval else {
                            continue
                        }
                    }
                    self.processed[id] = timestamp
                    self.processedList.append((id, timestamp))
                    self.buffer.insert(id)
                }

                if self.processedList.count > 1000 {
                    // A resubmission replaces the older timestamp. Only evict live
                    // entries if there are still more than 1000 distinct messages.
                    self.processedList.removeAll { entry in
                        self.processed[entry.0] != entry.1
                    }
                    if self.processedList.count > 1000 {
                        let count = self.processedList.count - 800
                        for (id, _) in self.processedList.prefix(count) {
                            self.processed.removeValue(forKey: id)
                        }
                        self.processedList.removeFirst(count)
                    }
                }
            }

            guard !self.buffer.isEmpty else {
                return
            }
            if self.timer == nil {
                var completionImpl: (() -> Void)?
                let timer = SwiftSignalKit.Timer(timeout: self.delay, repeat: false, completion: {
                    completionImpl?()
                }, queue: self.queue)
                completionImpl = { [weak self, weak timer] in
                    if let strongSelf = self {
                        if let timer = timer, strongSelf.timer === timer {
                            strongSelf.timer = nil
                        }
                        let buffer = strongSelf.buffer
                        strongSelf.buffer.removeAll()
                        strongSelf.process?(buffer)
                    }
                }
                self.timer = timer
                timer.start()
            }
        }
    }
}


final class ChatMessageVisibleThrottledProcessingManager {
    private let queue = Queue.mainQueue()
    
    private let interval: Double
    
    private var currentIds = Set<EngineMessageAndThreadId>()
    
    var process: ((Set<EngineMessageAndThreadId>) -> Void)?
    
    private let timer: SwiftSignalKit.Timer
    
    init(interval: Double = 5.0) {
        self.interval = interval
        
        var completionImpl: (() -> Void)?
        let timer = SwiftSignalKit.Timer(timeout: self.interval, repeat: true, completion: {
            completionImpl?()
        }, queue: self.queue)
        self.timer = timer
        timer.start()
                
        completionImpl = { [weak self] in
            if let strongSelf = self, !strongSelf.currentIds.isEmpty {
                strongSelf.process?(strongSelf.currentIds)
            }
        }
    }
    
    deinit {
        self.timer.invalidate()
    }
    
    func setProcess(process: @escaping (Set<EngineMessageAndThreadId>) -> Void) {
        self.queue.async {
            self.process = process
        }
    }
    
    func update(_ ids: Set<EngineMessageAndThreadId>) {
        self.queue.async {
            if self.currentIds != ids {
                self.currentIds = ids
                if !self.currentIds.isEmpty {
                    self.process?(self.currentIds)
                }
            }
        }
    }
}
