import Foundation
import Security

struct UpdateTrust: Equatable, Sendable {
    private static let developerID = """
    anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
    and certificate leaf[field.1.2.840.113635.100.6.1.13] exists
    """
    private static let wholeBundle = SecCSFlags(
        rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate,
    )

    let imageRequirement: String
    let appRequirement: String

    static func ofRunningApp() -> UpdateTrust? {
        var running: SecCode?
        var code: SecStaticCode?
        var signature: CFDictionary?
        var designated: SecRequirement?
        var text: CFString?
        guard
            SecCodeCopySelf([], &running) == errSecSuccess, let running,
            let rule = requirement(developerID), SecCodeCheckValidity(running, [], rule) == errSecSuccess,
            SecCodeCopyStaticCode(running, [], &code) == errSecSuccess, let code,
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &signature)
            == errSecSuccess,
            let team = (signature as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
            SecCodeCopyDesignatedRequirement(code, [], &designated) == errSecSuccess, let designated,
            SecRequirementCopyString(designated, [], &text) == errSecSuccess, let text
        else { return nil }
        return UpdateTrust(
            imageRequirement: "\(developerID) and certificate leaf[subject.OU] = \"\(team)\"",
            appRequirement: text as String,
        )
    }

    func checkImage(_ image: URL) throws(UpdateError) {
        try check(image, imageRequirement, [])
    }

    func checkApp(_ app: URL, version: AppVersion) throws(UpdateError) {
        try check(app, appRequirement, Self.wholeBundle)
        let found = Bundle(url: app)?.shortVersion ?? ""
        guard AppVersion(found) == version else {
            throw UpdateError(.trust, "O arquivo da versão \(version) tem a versão \(found).")
        }
    }

    private func check(_ file: URL, _ text: String, _ flags: SecCSFlags) throws(UpdateError) {
        var code: SecStaticCode?
        let opened = SecStaticCodeCreateWithPath(file as CFURL, [], &code)
        guard let code, let requirement = Self.requirement(text) else { throw Self.refusal(opened) }
        let checked = SecStaticCodeCheckValidity(code, flags, requirement)
        guard checked == errSecSuccess else { throw Self.refusal(checked) }
    }

    private static func refusal(_ status: OSStatus) -> UpdateError {
        UpdateError(.trust, SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)")
    }

    private static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        SecRequirementCreateWithString(text as CFString, [], &requirement)
        return requirement
    }
}

extension Bundle {
    var shortVersion: String? {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}
