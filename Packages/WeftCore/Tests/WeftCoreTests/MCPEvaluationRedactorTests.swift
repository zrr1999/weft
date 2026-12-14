import Foundation
import Testing
import WeftCore

struct MCPEvaluationRedactorTests {
    private func fields(_ values: [String] = [], passwords: [String] = []) throws -> MCPEvaluationRedactor.Fields {
        try #require(MCPEvaluationRedactor.Fields(["fields": values, "passwords": passwords]))
    }

    @Test(arguments: ["result", "value", "type", "number", "description", "subtype", "object", "array"])
    func pageFieldsCannotRenameEvaluationMetadata(_ field: String) throws {
        let filter = try MCPEvaluationRedactor(before: fields([field]), after: fields())
        let remote: [String: Any] = ["type": "number", "value": 42, "description": "42"]
        let response = try #require(filter.response(["result": remote]))
        let result = try #require(response["result"] as? [String: Any])
        #expect(result["value"] as? Int == 42)
        #expect(result["type"] as? String == "number")
        #expect(result["description"] as? String == "42")
        let array = try #require(filter.response(["result": ["type": "object", "subtype": "array"]])?["result"] as? [String: String])
        #expect(array == ["type": "object", "subtype": "array"])
    }

    @Test func coversBothSnapshotsAndProtectsDataInsideListsAndObjects() throws {
        let filter = try MCPEvaluationRedactor(before: fields(["before", "shared"]), after: fields(["after"], passwords: ["shared"]))
        let item: [String: Any] = [
            "before": "omit this entry", "withheld": "keep", "nested": ["before", "after", "shared"],
            "note": "from before to after", "ordinary": true, "empty": NSNull(),
        ]
        let remote: [String: Any] = ["type": "object", "value": item]
        let result = try #require(filter.response(["result": remote])?["result"] as? [String: Any])
        let value = try #require(result["value"] as? [String: Any])
        #expect(value["before"] == nil)
        #expect(value["withheld"] as? String == "keep")
        #expect(value["nested"] as? [[String: String]] == [
            ["withheld": "fieldValue"], ["withheld": "fieldValue"], ["withheld": "password"],
        ])
        #expect(value["note"] as? String == "from … to …")
        #expect(value["ordinary"] as? Bool == true)
        #expect(value["empty"] is NSNull)
        #expect(JSONSerialization.isValidJSONObject(result))
    }

    @Test func withholdsNumbersAndTheirDescriptionsWithoutChangingBooleans() throws {
        let filter = try MCPEvaluationRedactor(before: fields(["1", "42"]), after: fields())
        let raw: [String: Any] = ["type": "number", "value": 42, "description": "42"]
        let remote = try #require(filter.response(["result": raw])?["result"] as? [String: Any])
        #expect(remote["value"] as? [String: String] == ["withheld": "fieldValue"])
        #expect(remote["description"] as? String == "…")
        let flag: [String: Any] = ["type": "boolean", "value": true]
        let unmodified = try #require(filter.response(["result": flag])?["result"] as? [String: Any])
        #expect(unmodified["value"] as? Bool == true)
        #expect(filter.redacted("room 42") == "room 42")
    }

    @Test func coversErrorTextEncodedValuesAndOverlappingFields() throws {
        let password = "example-phrase"
        let encoded = Data(password.utf8).base64EncodedString()
        let filter = try MCPEvaluationRedactor(before: fields(["example", ""]), after: fields(passwords: [password]))
        #expect(filter.redacted("Error: \(password) / \(encoded)") == "Error: … / …")
        #expect(filter.redacted("") == "")
        let remote = try #require(filter.response(["result": ["type": "string", "value": encoded]])?["result"] as? [String: Any])
        #expect(remote["value"] as? [String: String] == ["withheld": "password"])
    }

    @Test func malformedCollectionOrResponseIsNotAnEmptyPage() throws {
        #expect(MCPEvaluationRedactor.Fields(["fields": ["input"]]) == nil)
        #expect(MCPEvaluationRedactor.Fields(["passwords": [1], "fields": []]) == nil)
        let filter = try MCPEvaluationRedactor(before: fields(), after: fields())
        #expect(filter.response(["result": ["value": "unclassified"]]) == nil)
        #expect(filter.response(["error": "unexpected"]) == nil)
        let reply = try #require(filter.response(["result": ["type": "undefined"]]))
        #expect(reply["result"] as? [String: String] == ["type": "undefined"])
    }
}
