import Foundation
import ObjectiveC
import PhotosUI

// Newer clients can carry default witnesses for both picker commands even
// when built without custom actions. Preserve Objective-C delegate callbacks
// where available. Only PhotosUI owns the selection and cancellation results.
@MainActor
private func forwardPickerAction(_ delegate: AnyObject, picker: PHPickerViewController, name: String) {
    guard let receiver = delegate as? NSObject else { return }
    let selector = NSSelectorFromString(name)
    guard receiver.responds(to: selector) else { return }
    // A delegate can expose an unrelated Objective-C method with this
    // selector. Never cast a non-void IMP or a scalar parameter to an object.
    guard let method = class_getInstanceMethod(type(of: receiver), selector),
          method_getNumberOfArguments(method) == 3 else { return }
    var result = [CChar](repeating: 0, count: 8)
    var argument = result
    method_getReturnType(method, &result, result.count)
    method_getArgumentType(method, 2, &argument, argument.count)
    guard result[0] == 118, argument[0] == 64, argument[1] != 63 else { return } // v, @ (excluding @? blocks)
    // If a bridged delegate routes back to its protocol default, stop the cycle.
    let slot = unsafeBitCast(selector, to: UnsafeRawPointer.self)
    guard objc_getAssociatedObject(receiver, slot) == nil else { return }
    objc_setAssociatedObject(receiver, slot, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    defer { objc_setAssociatedObject(receiver, slot, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    // Call a void selector as void rather than treating its result as an object.
    typealias Callback = @convention(c) (AnyObject, Selector, PHPickerViewController) -> Void
    let impl = method_getImplementation(method)
    let callback = unsafeBitCast(impl, to: Callback.self)
    callback(receiver, selector, picker)
}

extension PHPickerViewControllerDelegate {
    @_silgen_name("$s8PhotosUI30PHPickerViewControllerDelegatePAAE29pickerDidPerformPrimaryActionyySo0cdE0CF")
    @MainActor public func encorePickerPrimary17(_ picker: PHPickerViewController) {
        forwardPickerAction(self, picker: picker, name: "pickerDidPerformPrimaryAction:")
    }

    @_silgen_name("$s8PhotosUI30PHPickerViewControllerDelegatePAAE31pickerDidPerformSecondaryActionyySo0cdE0CF")
    @MainActor public func encorePickerSecondary17(_ picker: PHPickerViewController) {
        forwardPickerAction(self, picker: picker, name: "pickerDidPerformSecondaryAction:")
    }
}
