import Foundation
import Testing
import WeftCore

private func isAgentReturnable<T>(_: T.Type) -> Bool { false }
private func isAgentReturnable<T: MCPAgentReturnable>(_: T.Type) -> Bool { true }

private func toolText(_ result: MCPAgentResult) -> String {
    let content = result.content()
    let parts = content["content"] as? [[String: Any]] ?? []
    return parts.compactMap { $0["text"] as? String }.joined()
}

struct MCPAgentSurfaceTests {
    private let password = "s3cret-pass"
    private let field = "ada@example.com"
    private let page = MCPIncognitoPage(title: "Vault ledger", url: "https://bank.example/vault/9912", body: "balance 9912-secret")

    private var secrets: MCPSecrets {
        MCPSecrets(passwords: [password], fieldValues: [field, "typed"], incognito: [page])
    }

    @Test func secretsAreNotAgentResults() {
        #expect(!isAgentReturnable(MCPSecret.self))
        #expect(!isAgentReturnable(MCPIncognitoPage.self))
        #expect(isAgentReturnable(MCPAgentResult.self))
        #expect(isAgentReturnable(MCPAgentElement.self))
    }

    @Test func scriptResultOmitsSecrets() {
        let raw: [String: Any] = [
            "password": password,
            "email": field,
            "note": "see \(password) and \(field)",
            "title": page.title,
            "url": page.url,
            "body": page.body,
            "ok": "Hello",
            "flag": true,
            "n": 3,
            "list": [password, "keep"],
        ]
        let result = MCPAgentResult.disclosing(raw, secrets: secrets)
        let text = toolText(result)
        #expect(!text.contains(password))
        #expect(!text.contains(field))
        #expect(!text.contains(page.title))
        #expect(!text.contains("9912"))
        #expect(!text.contains("balance"))
        #expect(!text.contains("bank.example"))
        #expect(text.contains("Hello"))
        #expect(text.contains("keep"))
        #expect(text.contains("true"))
        #expect(text.contains("withheld"))
        #expect(result.content()["isError"] as? Bool == false)
    }

    @Test func shortSecretsMatchOnlyTheWholeString() {
        let raw: [String: Any] = ["exact": "ab", "inside": "xxabxx", "word": "see typed now", "whole": "typed"]
        let text = toolText(MCPAgentResult.disclosing(raw, secrets: MCPSecrets(passwords: ["ab"], fieldValues: ["typed"])))
        #expect(!text.contains("\"ab\""))
        #expect(text.contains("xxabxx"))
        #expect(!text.contains("typed"))
        #expect(text.contains("see … now"))
    }

    @Test func numbersThatAreFieldValuesAreWithheld() {
        let text = toolText(MCPAgentResult.disclosing(
            ["n": 42, "s": "42", "room": "room 42"] as [String: Any],
            secrets: MCPSecrets(fieldValues: ["42"])))
        #expect(!text.contains("\"42\""))
        #expect(text.contains("room 42"))
        #expect(!text.contains("\"n\":42") && !text.contains("\"n\" : 42"))
    }

    @Test func emptyFieldValueIsNotASecret() {
        let text = toolText(MCPAgentResult.disclosing(
            ["blank": "", "ok": "Hello"] as [String: Any],
            secrets: MCPSecrets(fieldValues: [""])))
        #expect(text.contains("\"blank\":\"\""))
        #expect(text.contains("Hello"))
        #expect(!text.contains("withheld"))
    }

    @Test func encodedPasswordCannotComeBack() {
        let encoded = Data(password.utf8).base64EncodedString()
        let text = toolText(MCPAgentResult.disclosing(
            ["stolen": encoded, "plain": password] as [String: Any],
            secrets: MCPSecrets(passwords: [password])))
        #expect(!text.contains(encoded))
        #expect(!text.contains(password))
        #expect(text.contains("password"))
    }

    @Test func collectorPayloadIsNotAToolResult() {
        let collected = MCPSecrets.collected(["passwords": [password], "fields": [field]])
        #expect(collected == MCPSecrets(passwords: [password], fieldValues: [field]))
        #expect(MCPSecrets.collected(["passwords": [password]]) == nil)
        let text = toolText(MCPAgentResult.disclosing(
            ["passwords": [password], "fields": [field], "title": "Hello"] as [String: Any],
            secrets: collected ?? .none))
        #expect(!text.contains(password))
        #expect(!text.contains(field))
        #expect(text.contains("Hello"))
    }

    @Test func passwordWinsWhenTheSameCharactersAreBoth() {
        let text = toolText(MCPAgentResult.disclosing(
            ["v": "same-secret"] as [String: Any],
            secrets: MCPSecrets(passwords: ["same-secret"], fieldValues: ["same-secret"])))
        #expect(text.contains("\"withheld\":\"password\""))
        #expect(!text.contains("fieldValue"))
        #expect(!text.contains("same-secret"))
    }

    @Test func errorTextCannotCarryAPassword() {
        let result = MCPAgentResult.disclosing(
            ["error": "Uncaught Error: \(password)"] as [String: Any],
            secrets: MCPSecrets(passwords: [password]),
            failed: true)
        #expect(!toolText(result).contains(password))
        #expect(result.content()["isError"] as? Bool == true)
    }

    @Test func snapshotRowHasNoValue() {
        let element = MCPAgentElement(role: "textbox", name: "Password", ref: "e1", properties: [
            "value": password, "password": field, "focused": true,
        ])
        let data = try! JSONSerialization.data(withJSONObject: element.object(), options: [.sortedKeys])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains(password))
        #expect(!text.contains(field))
        #expect(!text.contains("\"value\""))
        #expect(text.contains("\"focused\":true"))
        #expect(text.contains("\"role\":\"textbox\""))
        let returned = toolText(element.agentResult())
        #expect(!returned.contains(password))
    }

    @Test func incognitoPageIsNotAListedTab() throws {
        let result = MCPAgentResult.tabs([
            .ordinary(MCPListedTab(json: [
                "id": "1", "title": "News", "url": "https://news.example",
                "selected": true, "splitPaneIndex": 0, "splitPaneCount": 2,
                "body": page.body, "password": password, "value": field,
                "dialog": ["type": "alert", "message": "Hello"],
            ])),
            .incognito(page),
        ])
        let text = toolText(result)
        // JSONSerialization writes slashes as \/, so the URL is read back, not matched raw.
        let rows = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        #expect(rows.count == 1)
        #expect(rows[0]["title"] as? String == "News")
        #expect(rows[0]["url"] as? String == "https://news.example")
        #expect(rows[0]["selected"] as? Bool == true)
        #expect((rows[0]["dialog"] as? [String: Any])?["message"] as? String == "Hello")
        #expect(!text.contains(page.title))
        #expect(!text.contains("9912"))
        #expect(!text.contains(password))
        #expect(!text.contains(field))
        #expect(!text.contains("\"body\""))
        #expect(!text.contains("\"value\""))
        let row = MCPListedTab(json: ["id": "1", "splitPaneIndex": 0, "selected": true]).object()
        #expect(row["splitPaneIndex"] as? Int == 0 || row["splitPaneIndex"] as? Int64 == 0)
        #expect(row["selected"] as? Bool == true)
    }
}
