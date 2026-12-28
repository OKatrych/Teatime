import ServiceManagement

package protocol LoginItemControlling {
    var isEnabled: Bool { get }
    var needsApproval: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

package struct LoginItem: LoginItemControlling {
    package init() {}
    package var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    package var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    package func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
