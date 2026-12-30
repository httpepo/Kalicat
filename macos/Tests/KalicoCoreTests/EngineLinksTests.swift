import Foundation
@testable import KalicoCore
import Testing

struct EngineLinksTests {
    @Test(arguments: [
        "https://jobs.lever.co/acme/1", "http://boards.greenhouse.io/acme/jobs/2", "HTTPS://acme.com/careers",
    ])
    func webLinksOpen(_ link: String) {
        #expect(EngineLinks.web(link)?.absoluteString == link)
    }

    @Test(arguments: [
        "file:///Applications/Calculator.app", "javascript:alert(1)", "smb://evil.example/share", "vnc://evil.example",
        "kalico-evil://run", "mailto:jobs@acme.com", "https:///no-host", "not a link",
    ])
    func otherSchemesDoNot(_ link: String) {
        #expect(EngineLinks.web(link) == nil)
    }

    @Test func anApplicationAddressBecomesAnEncodedMailto() throws {
        #expect(EngineLinks.web("jobs@acme.com")?.absoluteString == "mailto:jobs@acme.com")
        let url = try #require(EngineLinks.web("jobs@acme.com?cc=boss@acme.com&body=hi"))
        #expect(url.scheme == "mailto" && url.query == nil)
        #expect(url.absoluteString == "mailto:jobs@acme.com%3Fcc=boss@acme.com&body=hi")
    }

    @Test func onlyDocumentsOpenWithTheirApp() throws {
        #expect(EngineLinks.canOpen(URL(filePath: "/p/data/resumes/Acme.pdf")))
        #expect(EngineLinks.canOpen(URL(filePath: "/p/data/logs/failed-job7-20261213-091000.PNG")))
        #expect(!EngineLinks.canOpen(URL(filePath: "/p/data/resumes/Acme.app")))
        #expect(!EngineLinks.canOpen(URL(filePath: "/p/data/resumes/run.command")))
        #expect(try !EngineLinks.canOpen(#require(URL(string: "https://acme.com/resume.pdf"))))
    }
}
