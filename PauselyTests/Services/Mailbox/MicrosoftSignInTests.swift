import XCTest
@testable import Pausely

/// Microsoft's sign-in, as a release build offers it for Outlook, Hotmail, Live and MSN: what each way
/// back from Microsoft's page means, a work or school account its organization hasn't approved, and that
/// a cancelled or refused sign-in leaves nothing connected. Against stand-ins for Microsoft's servers;
/// no test signs in for real.
@MainActor
final class MicrosoftSignInTests: XCTestCase {

    private let state = "state-123"
    private func callback(_ query: String) -> URL { URL(string: "msauth.com.pausely.app.Pausely://auth?\(query)")! }

    private func outcome(_ query: String, provider: OAuthSession.Provider? = nil) -> Result<String, MailboxError> {
        do { return .success(try OAuthSession.code(from: callback(query), state: state, provider: provider ?? MicrosoftGraphProvider.oauth)) } catch {
            return .failure(error as? MailboxError ?? .server("\(error)"))
        }
    }

    // MARK: Microsoft's page

    func testWhatEachWayBackFromMicrosoftsPageMeans() {
        XCTAssertEqual(outcome("code=abc&state=\(state)"), .success("abc"))
        XCTAssertEqual(outcome("code=abc&state=other"),
                       .failure(.insecure(L10n.string("The sign-in response didn't match this request, so Pausely ignored it."))))
        XCTAssertEqual(outcome("state=\(state)"), .failure(.authFailed(L10n.string("No sign-in code came back."))))
        // Declined, or a work account's "Need admin approval" page left: said, not dropped silently.
        XCTAssertEqual(outcome("error=access_denied"), .failure(.notApproved))
        XCTAssertEqual(outcome("error=access_denied&error_description=AADSTS65004%3A+User+declined+to+consent"), .failure(.notApproved))
        XCTAssertEqual(outcome("error=access_denied&error_subcode=bad_token"), .failure(.notApproved))
        // Microsoft's own Cancel button: a quiet stop, as when the sheet is closed, never "your organization must approve".
        XCTAssertEqual(outcome("error=access_denied&error_subcode=cancel"), .failure(.cancelled))
        XCTAssertEqual(outcome("error=access_denied&error_subcode=cancel&error_description=AADSTS65004%3A+User+declined+to+consent"),
                       .failure(.cancelled))
        // Unless what comes back names an organization's refusal.
        XCTAssertEqual(outcome("error=access_denied&error_subcode=cancel&error_description=AADSTS90094%3A+Admin+approval"), .failure(.notApproved))
        // An organization's own refusals, whatever the error word.
        for code in OAuthSession.organizationRefusals {
            XCTAssertEqual(outcome("error=invalid_request&error_description=\(code)%3A+details"), .failure(.notApproved), code)
        }
        XCTAssertEqual(outcome("error=consent_required"), .failure(.notApproved))
        XCTAssertEqual(outcome("error=server_error"), .failure(.authFailed(L10n.string("Sign-in didn't finish (\("server_error"))."))))
    }

    /// Google's "access_denied" is its Cancel button: a stop, not a problem to explain.
    func testGooglesCancelStaysAQuietStop() {
        XCTAssertEqual(outcome("error=access_denied", provider: GmailMailboxProvider.oauth), .failure(.cancelled))
        XCTAssertFalse(GmailMailboxProvider.oauth.refusalsCanBeAnOrganizations)
        XCTAssertTrue(MicrosoftGraphProvider.oauth.refusalsCanBeAnOrganizations)
    }

    /// The message names what happened, that nothing was connected, the organization, and the other ways
    /// in, which the page then offers as buttons.
    func testTheRefusalSaysWhatToDoInstead() throws {
        let message = try XCTUnwrap(MailboxError.notApproved.errorDescription)
        XCTAssertEqual(message, "Microsoft didn't give Pausely access to this mailbox, so nothing was connected. A work or school account may need its organization's approval first: its IT administrator can give it. Until then, you can import from screenshots or add subscriptions by hand.")
        XCTAssertTrue(InboxSignInProblem.offersOtherWays(message))
        XCTAssertFalse(InboxSignInProblem.offersOtherWays(MailboxError.authExpired.errorDescription ?? ""))
    }

    // MARK: Against stand-ins for Microsoft's servers

    private var tookOver = false

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipIf(MailboxAccountStore.all().contains { !$0.address.hasSuffix(".test") }
                      || InboxScanner.shared.accounts.contains { !$0.address.hasSuffix(".test") },
                      "real inboxes are connected on this simulator")
        StrictMicrosoft.reset()
        MailboxHTTP.useStandIns([StrictMicrosoft.self])
        tookOver = true
        await InboxScanner.shared.disconnectAll()
    }

    override func tearDown() async throws {
        guard tookOver else { return }
        await InboxScanner.shared.disconnectAll()
        InboxScanner.shared.error = nil
        MailboxHTTP.useStandIns([])
        tookOver = false
    }

    /// Every Keychain item the mail code holds, by name.
    private func mailSecrets() -> Set<String> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.pausely.app.mailbox",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]] else { return [] }
        return Set(list.compactMap { $0[kSecAttrAccount as String] as? String })
    }

    /// Signed in, but Microsoft won't let Pausely read the mailbox (an organization's rule): the page says
    /// so, and no inbox, token or refresh token is left behind.
    func testRefusedAfterSigningInLeavesNothingConnected() async {
        let secretsBefore = mailSecrets()
        StrictMicrosoft.graphStatus = 403
        let tokens = OAuthSession.Tokens(accessToken: "granted", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3_600))
        await InboxScanner.shared.connect { try await MicrosoftGraphProvider.finishConnect(tokens) }
        XCTAssertEqual(InboxScanner.shared.error, MailboxError.notApproved.errorDescription)
        XCTAssertTrue(InboxScanner.shared.accounts.isEmpty)
        XCTAssertTrue(MailboxAccountStore.all().isEmpty)
        XCTAssertEqual(mailSecrets(), secretsBefore, "no token kept")
        XCTAssertEqual(StrictMicrosoft.requests, ["graph.microsoft.com/v1.0/me"], "asked only for the address")
    }

    /// The same, said by the token endpoint (consent withdrawn by an administrator): not "your sign-in expired".
    func testAnOrganizationsRefusalAtTheTokenEndpoint() async {
        StrictMicrosoft.tokenError = ["error": "invalid_grant",
                                      "error_description": "AADSTS65001: The user or administrator has not consented to use the application."]
        do {
            _ = try await OAuthSession.refresh(MicrosoftGraphProvider.oauth, refreshToken: "refresh")
            XCTFail("refused")
        } catch {
            XCTAssertEqual(error as? MailboxError, .notApproved)
        }
        StrictMicrosoft.tokenError = ["error": "invalid_grant", "error_description": "AADSTS70008: The refresh token has expired."]
        do {
            _ = try await OAuthSession.refresh(MicrosoftGraphProvider.oauth, refreshToken: "refresh")
            XCTFail("refused")
        } catch {
            XCTAssertEqual(error as? MailboxError, .authExpired, "an expired sign-in is still asked to reconnect")
        }
    }

    /// A sign-in closed or cancelled on Microsoft's page: nothing is said and nothing is kept.
    func testACancelledSignInLeavesNothingConnected() async {
        let secretsBefore = mailSecrets()
        await InboxScanner.shared.connect { throw MailboxError.cancelled }
        XCTAssertNil(InboxScanner.shared.error)
        XCTAssertTrue(InboxScanner.shared.accounts.isEmpty)
        XCTAssertEqual(mailSecrets(), secretsBefore)
    }
}

/// Plays graph.microsoft.com and login.microsoftonline.com refusing: Graph with `graphStatus`, the token
/// endpoint with `tokenError`. Anything else it is asked for fails the request.
final class StrictMicrosoft: URLProtocol {
    nonisolated(unsafe) static var graphStatus = 403
    nonisolated(unsafe) static var tokenError: [String: String] = [:]
    nonisolated(unsafe) static var requests: [String] = []

    static func reset() { graphStatus = 403; tokenError = [:]; requests = [] }

    override class func canInit(with request: URLRequest) -> Bool {
        ["graph.microsoft.com", "login.microsoftonline.com"].contains(request.url?.host ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        Self.requests.append((url.host ?? "") + url.path)
        let isToken = url.host == "login.microsoftonline.com"
        let status = isToken ? 400 : Self.graphStatus
        let body: [String: Any] = isToken ? Self.tokenError : ["error": ["code": "ErrorAccessDenied", "message": "Access is denied."]]
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (try? JSONSerialization.data(withJSONObject: body)) ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
}
