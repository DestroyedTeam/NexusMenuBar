import Foundation
import ObjectiveC
import Darwin

/// A defensive, selector-by-selector bridge to Apple's private MenuBarClientCore framework.
public final class MenuBarClientCoreBridge: @unchecked Sendable {
    private var handle: UnsafeMutableRawPointer?
    private var assertion: AnyObject?
    public private(set) var isAvailable = false

    public init() {
        let path = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
        handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL)
        guard handle != nil,
              let config = NSClassFromString("MBAssessmentModeConfiguration"),
              let assertion = NSClassFromString("MBAssessmentModeAssertion"),
              config.instancesRespond(to: NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")),
              assertion.instancesRespond(to: NSSelectorFromString("activateWithConfiguration:completionHandler:")) else {
            return
        }
        isAvailable = true
    }

    deinit {
        invalidate()
        if let handle { dlclose(handle) }
    }

    @discardableResult
    public func activate(
        allowedSystemItems: [Int],
        allowedBundleIdentifiers: [String],
        completion: ((Error?) -> Void)? = nil
    ) -> Bool {
        guard isAvailable,
              let configClass = NSClassFromString("MBAssessmentModeConfiguration"),
              let assertionClass = NSClassFromString("MBAssessmentModeAssertion"),
              let configObject = configClass.alloc() as? NSObject,
              let assertionObject = assertionClass.alloc() as? NSObject else {
            return false
        }

        if assertion != nil {
            invalidate()
        }

        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
        guard let msgSendPtr = dlsym(defaultHandle, "objc_msgSend") else { return false }

        let sendInit = unsafeBitCast(
            msgSendPtr,
            to: (@convention(c) (AnyObject, Selector, AnyObject, AnyObject) -> AnyObject?).self
        )
        let initSel = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
        let systemItems = allowedSystemItems.map(NSNumber.init) as NSArray
        let bundleItems = allowedBundleIdentifiers as NSArray
        guard let config = sendInit(configObject, initSel, systemItems, bundleItems) else { return false }

        let activateSel = NSSelectorFromString("activateWithConfiguration:completionHandler:")
        let sendActivate = unsafeBitCast(
            msgSendPtr,
            to: (@convention(c) (AnyObject, Selector, AnyObject, @escaping (NSError?) -> Void) -> Void).self
        )
        assertion = assertionObject
        sendActivate(assertionObject, activateSel, config) { [weak self] (error: NSError?) in
            if error != nil { self?.assertion = nil }
            completion?(error)
        }
        return true
    }

    public func invalidate() {
        guard let assertion else { return }
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
        if let msgSendPtr = dlsym(defaultHandle, "objc_msgSend") {
            let sendInvalidate = unsafeBitCast(
                msgSendPtr,
                to: (@convention(c) (AnyObject, Selector) -> Void).self
            )
            sendInvalidate(assertion, NSSelectorFromString("invalidate"))
        }
        self.assertion = nil
    }
}
