import WeftCore
import Foundation
import Testing

struct PullRequestPreviewTests {
    let now = Date(timeIntervalSince1970: 10_000)

    @Test func settingsAndURLs() throws {
        var settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(settings.pullRequestPreviews)
        for url in ["https://github.com/a/b/pull/3", "https://github.com/a/b/pull/3/files"] {
            #expect(SidebarTabPreview.kind(for: url, settings: settings) == .pullRequest)
        }
        for url in ["https://github.com/a/b/issues/3", "http://github.com/a/b/pull/3", "https://github.com/a/b/pull/no", "https://other.com/a/b/pull/3"] {
            #expect(SidebarTabPreview.kind(for: url, settings: settings) == nil)
        }
        #expect(SidebarTabPreview.pullRequest.turnOffTitle == nil)
        SidebarTabPreview.pullRequest.turnOff(&settings)
        #expect(!settings.pullRequestPreviews)
        #expect(SidebarTabPreview.kind(for: "https://github.com/a/b/pull/3", settings: settings) == nil)
        #expect(try !JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).pullRequestPreviews)
    }

    @Test func modelFixtureKeepsSnapshotDetails() throws {
        let (sidebar, _) = try ModelFixtureTests.load("sidebar-plugin-folder.json", as: SidebarDocument.self)
        let items = sidebar.items.flatMap { $0.liveFolder?.plugin?.snapshot?.items ?? [] }
        let item = try #require(items.first { $0.url == "https://github.com/example/app/pull/9" })
        #expect(item.updatedAt == ISO8601DateFormatter().date(from: "2026-11-24T09:00:00Z"))
        #expect(item.revision == String(repeating: "a", count: 40))
        #expect(item.details == .init(draft: true, commentCount: 2, labels: [.init(name: "ui", color: "D97757"), .init(name: "tests")], tasks: .init(done: 2, total: 4)))
    }

    @Test func malformedDetailsKeepTheItem() throws {
        let source = #"{"id":"pr","url":"https://github.com/a/b/pull/3","title":"Keep me","updatedAt":"bad","revision":12,"details":{"draft":true,"commentCount":-1,"tasks":{"done":3,"total":2},"labels":[{"color":"fff"},{"name":""},{"name":"keep","color":12},7]}}"#
        let item = try JSONDecoder().decode(LiveFolderPluginItem.self, from: Data(source.utf8))
        #expect(item.title == "Keep me" && item.details?.draft == true)
        #expect(item.updatedAt == nil && item.revision == nil)
        #expect(item.details?.commentCount == nil && item.details?.tasks == nil)
        #expect(item.details?.labels == [.init(name: "keep")])
        for bad in ["7", "[]", "null", #"{"draft":7,"commentCount":"2","labels":false,"tasks":false}"#] {
            let data = Data("{\"id\":\"pr\",\"url\":\"https://github.com/a/b/pull/3\",\"title\":\"Keep me\",\"details\":\(bad)}".utf8)
            let decoded = try JSONDecoder().decode(LiveFolderPluginItem.self, from: data)
            #expect(decoded.details?.draft == nil && decoded.details?.commentCount == nil)
            #expect(decoded.details?.labels == nil && decoded.details?.tasks == nil)
        }
    }

    @Test func liveRowStatusPrecedesTheAuthorAndStaysOnItsPullRequest() throws {
        let url = "https://github.com/example/widget/pull/3"
        var tab = TabData(url: url + "/files")
        tab.liveItemURL = url
        tab.liveSubtitle = "octocat"
        let status = PullRequestRowStatus(conflicts: true, checks: .init(passed: 10, failed: 1, pending: 4))
        #expect(tab.sidebarSubtitle(developerMode: false, pullRequestStatus: status) == "Conflicts · CI 1 failed · 4 pending · octocat")
        #expect(status.summary(compact: true) == "Conflicts · CI ×1 ◷4")
        #expect(tab.sidebarSubtitle(developerMode: true, pullRequestStatus: status) == "Conflicts · CI 1 failed · 4 pending · github.com")
        #expect(tab.sidebarSubtitle(developerMode: false, pullRequestStatus: .init()) == "octocat")
        tab.url = "https://github.com/example/widget/pull/30"
        #expect(tab.sidebarSubtitle(developerMode: false, pullRequestStatus: status) == "octocat")
        for (checks, text): (PullRequestChecks, String?) in [
            (.init(passed: 2, skipped: 1), "CI passed"), (.init(failed: 2), "CI 2 failed"),
            (.init(pending: 1), "CI 1 pending"), (.init(skipped: 2), "CI skipped"), (.init(), nil)
        ] {
            #expect(PullRequestRowStatus(checks: checks).summary == text)
        }
        #expect(PullRequestRowStatus(conflicts: true).summary == "Conflicts")
        let malformed = #"{"conflicts":true,"checks":{"failed":-5}}"#
        #expect(try JSONDecoder().decode(PullRequestRowStatus.self, from: Data(malformed.utf8)).summary == "Conflicts")
    }

    @Test func rowIndicatorShowsTheMostUrgentKnownStatus() {
        #expect(PullRequestRowStatus(conflicts: true).indicator == .blocked)
        #expect(PullRequestRowStatus(conflicts: true, checks: .init(passed: 4)).indicator == .blocked)
        #expect(PullRequestRowStatus(checks: .init(passed: 1, failed: 1, pending: 2)).indicator == .blocked)
        #expect(PullRequestRowStatus(checks: .init(passed: 2, pending: 1)).indicator == .pending)
        #expect(PullRequestRowStatus(checks: .init(passed: 2, skipped: 1)).indicator == .passed)
        #expect(PullRequestRowStatus(checks: .init(skipped: 2)).indicator == .skipped)
        #expect(PullRequestRowStatus(conflicts: false, checks: .init()).indicator == nil)
        #expect(PullRequestRowStatus().indicator == nil)
    }

    @Test func listAndActiveRowUseFiveMinutesAndInactiveRowsUseOneHour() throws {
        var folder = LiveFolderData()
        folder.plugin = .init(id: "weft.github", settings: [:], filters: [], sessionOrigins: [])
        folder.lastFetch = now
        #expect(!folder.isRefreshDue(now: now.addingTimeInterval(299), defaultInterval: 120, retryInterval: 30))
        #expect(folder.isRefreshDue(now: now.addingTimeInterval(300), defaultInterval: 120, retryInterval: 30))
        folder.plugin?.id = "weft.gitlab"
        #expect(folder.effectiveRefreshInterval(default: 120) == 120)

        var status = try JSONDecoder().decode(PullRequestRowStatus.self, from: Data(#"{"conflicts":true}"#.utf8))
        #expect(status.lastAttempt == nil)
        status.update(.init(conflicts: true, checks: .init()), at: now)
        let saved = try JSONEncoder().encode(status)
        let cached = try JSONDecoder().decode(PullRequestRowStatus.self, from: saved)
        func plan(_ demand: PullRequestDemand, _ age: TimeInterval) -> PullRequestDemand.Plan {
            demand.plan(lastAttempt: cached.lastAttempt, now: now.addingTimeInterval(age), inFlight: false)
        }
        #expect(plan(.active, 299) == .keep)
        #expect(plan(.active, 300) == .fetch)
        #expect(plan(.inactive, 3599) == .keep)
        #expect(plan(.inactive, 3600) == .fetch)
        #expect(plan(.inactive, -1) == .fetch)
        #expect(plan(.off, 7200) == .keep)
        #expect(PullRequestDemand.active.plan(lastAttempt: nil, now: now, inFlight: true) == .join)
    }

    @Test func partialResultsPreserveIndependentSuccessTimesAndThrottleRetries() throws {
        let legacy = Data(#"{"conflicts":true,"fetchedAt":3}"#.utf8)
        var status = try JSONDecoder().decode(PullRequestRowStatus.self, from: legacy)
        #expect(status.conflictsAt == Date(timeIntervalSinceReferenceDate: 3))
        status.update(.init(checks: .init(passed: 2)), at: now)
        #expect(status.conflicts == true && status.hasStaleValues && status.indicator == .blocked)
        #expect(status.summary == "Conflicts · CI passed · Last known")
        #expect(status.checksAt == now && status.failedAt == now)
        let later = now.addingTimeInterval(300)
        status.update(.init(conflicts: false), at: later)
        #expect(status.conflictsAt == later && status.checksAt == now)
        #expect(status.lastAttempt == later && status.hasStaleValues)
        let saved = try JSONEncoder().encode(status)
        #expect(try JSONDecoder().decode(PullRequestRowStatus.self, from: saved) == status)
        status.update(.init(conflicts: false, checks: .init()), at: later)
        #expect(status.failedAt == nil && !status.hasStaleValues && status.summary == nil)
    }

    @Test func aListRefreshReusesOnlyTheMatchingPullRequestVersion() {
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR", updatedAt: now, revision: "one")
        item.rowStatus = PullRequestRowStatus(checks: .init(pending: 1))
        item.rowStatus?.update(.init(conflicts: false, checks: .init(pending: 1)), at: now)
        func refreshed(_ change: (inout LiveFolderPluginItem) -> Void) -> PullRequestRowStatus? {
            var incoming = item
            incoming.rowStatus = nil
            change(&incoming)
            var snapshot = LiveFolderPluginSnapshot(items: [incoming])
            snapshot.reusePullRequestStatuses(from: [.init(items: [item])], profile: "Default")
            return snapshot.items.first?.rowStatus
        }
        #expect(refreshed { $0.updatedAt = now.addingTimeInterval(60) } == item.rowStatus)
        #expect(refreshed { $0.url += "0" } == nil)
        #expect(refreshed { $0.revision = "two" } == nil)
        item.revision = nil
        #expect(refreshed { $0.title = "New title" } == item.rowStatus)
        #expect(refreshed { $0.updatedAt = now.addingTimeInterval(60) } == nil)
    }

    @Test func hoverUsesTheRowRollupEvenIfJobDetailsDisagree() {
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR")
        item.rowStatus = .init(conflicts: true, checks: .init(passed: 10, failed: 1, pending: 4, skipped: 1))
        item.rowStatus?.addFailureNames(.init(passed: 10))
        let card = PullRequestPreview.card(item: item, now: now)
        #expect(card.conflicts && card.failing.isEmpty)
        #expect(card.extraFailing == 0)
        #expect(card.checks?.state == .failed)
        #expect(card.checks?.passed == 11 && card.checks?.total == 16)
        item.rowStatus = .init(conflicts: false, checks: .init())
        item.rowStatus?.addFailureNames(.init(failed: 1))
        #expect(PullRequestPreview.card(item: item, now: now).checks == nil)
    }

    @Test func responsesKeepFieldsIndependentAndDistinguishVersionChanges() {
        let partial = Data(#"{"conflicts":true,"checks":{"failed":-1}}"#.utf8)
        guard case .status(let status) = PullRequestUpdate(resource: .status, data: partial) else {
            Issue.record("Missing status")
            return
        }
        #expect(status.conflicts == true && status.checks == nil)
        let changed = Data(#"{"headChanged":true}"#.utf8)
        guard case .headChanged = PullRequestUpdate(resource: .status, data: changed) else {
            Issue.record("Expected a new head")
            return
        }
        let jobs = Data(#"{"checks":{"passed":1,"failed":1,"skipped":0,"pending":0,"failing":["Tests"]}}"#.utf8)
        guard case .failureNames(let checks) = PullRequestUpdate(resource: .failureNames, data: jobs),
              case .failureNames(nil) = PullRequestUpdate(resource: .failureNames, data: nil) else {
            Issue.record("Hover detail must stay separate from the rollup")
            return
        }
        #expect(checks?.failing == ["Tests"])
    }

    @Test func selectionReevaluatesTheSameCachedValueAndHoverJoins() throws {
        let key = PullRequestKey(.init(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR"), profile: "Default")
        var pool = PullRequestRequests()
        var status = PullRequestRowStatus()
        status.update(.init(conflicts: false, checks: .init(passed: 1)), at: now.addingTimeInterval(-480))
        #expect(pool.begin(key, status: status, demand: .inactive, now: now, hover: true) == nil)
        let started = pool.begin(key, status: status, demand: .active, now: now, hover: false)
        let ticket = try #require(started)
        #expect(ticket.resource == .status)
        #expect(pool.begin(key, status: status, demand: .active, now: now, hover: true) == nil)
    }

    @Test func unversionedStatusesExpireWithTheList() {
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR")
        var incoming = LiveFolderPluginSnapshot(items: [item])
        item.rowStatus = .init(conflicts: true)
        incoming.reusePullRequestStatuses(from: [.init(items: [item])], profile: "Default")
        #expect(incoming.items.first?.rowStatus == nil)
    }

    @Test func rowAndHoverShareFlightsAcrossWindowsAndRespectTheGlobalLimit() throws {
        var pool = PullRequestRequests()
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR", updatedAt: now, revision: "one")
        func start(_ profile: String) -> PullRequestRequests.Ticket? {
            pool.begin(.init(item, profile: profile), status: nil, demand: .active, now: now, hover: true)
        }
        let first = try #require(start("Default"))
        #expect(first.resource == .status)
        item.url = "https://github.com/A/B/pull/3/files"
        item.updatedAt = now.addingTimeInterval(1)
        #expect(start("Default") == nil)
        #expect(start("Work") != nil)
        item.revision = "two"
        #expect(start("Default") != nil)
        item.revision = nil
        #expect(start("Default") == nil)
        #expect({ pool.finish(first) }())
        #expect(start("Default") != nil)
        #expect({ !pool.finish(first) }())
        item.updatedAt = nil
        #expect(PullRequestKey(item, profile: "Default", folder: UUID()) != PullRequestKey(item, profile: "Default", folder: UUID()))
    }

    @Test func hoverOnlyLoadsNamesForTheCurrentFailedRollup() throws {
        let key = PullRequestKey(.init(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR"), profile: "Default")
        var pool = PullRequestRequests()
        var status = PullRequestRowStatus()
        let failed = PullRequestRowStatus(conflicts: false, checks: .init(failed: 1, pending: 3))
        status.update(failed, at: now)
        func start(_ demand: PullRequestDemand, hover: Bool = true) -> PullRequestRequests.Ticket? {
            pool.begin(key, status: status, demand: demand, now: now, hover: hover)
        }
        #expect(start(.inactive, hover: false) == nil)
        #expect(start(.off) == nil)
        let first = try #require(start(.active))
        #expect(first.resource == .failureNames)
        #expect(start(.active) == nil)
        #expect({ pool.finish(first) }())
        status.addFailureNames(nil)
        #expect(start(.active) == nil)
        status.update(failed, at: now)
        let next = try #require(start(.active))
        #expect({ !pool.finish(first) }())
        #expect(start(.active) == nil)
        #expect({ pool.finish(next) }())
        status.addFailureNames(.init(failed: 1, failing: ["Build"]))
        #expect(status.failureNames == ["Build"] && status.checks?.pending == 3)
        let saved = try JSONEncoder().encode(status)
        #expect(try JSONDecoder().decode(PullRequestRowStatus.self, from: saved).failureNames == nil)
        status.update(.init(conflicts: false, checks: .init(passed: 2)), at: now)
        #expect(status.failureNames == nil && start(.active) == nil)
    }

    /// A plugin's checks answer is untrusted: counts below zero or too big to add up are refused
    /// (as no checks), so the card never overflows `passed + skipped` and crashes.
    @Test func outOfRangeCheckCountsAreRefused() throws {
        let big = Int.max / 2 + 1
        for bad in [#"{"passed":-1,"failed":0,"pending":0,"skipped":0,"failing":[]}"#,
                    #"{"passed":\#(big),"failed":0,"pending":0,"skipped":\#(big),"failing":[]}"#,
                    #"{"passed":0,"failed":\#(PullRequestChecks.maxCount + 1),"pending":0,"skipped":0,"failing":[]}"#] {
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(PullRequestChecks.self, from: Data(bad.utf8)) }
        }
        let good = #"{"passed":3,"failed":1,"pending":0,"skipped":2,"failing":["lint"]}"#
        let checks = try JSONDecoder().decode(PullRequestChecks.self, from: Data(good.utf8))
        #expect(checks == .init(passed: 3, failed: 1, skipped: 2, failing: ["lint"]))
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR")
        item.rowStatus = .init(checks: checks)
        let card = PullRequestPreview.card(item: item, now: now)
        #expect(card.checks?.state == .failed && card.checks?.passed == 5 && card.checks?.total == 6)
    }

    @Test func statusRowHoldsTheChecksSlotWhileLoading() {
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR")
        let loading = PullRequestPreview.card(item: item, now: now)
        #expect(loading.showsStatusRow && loading.reservesChecksSlot)
        for result: PullRequestChecks? in [nil, .init(), .init(passed: 2)] {
            item.rowStatus = .init(checks: result)
            let card = PullRequestPreview.card(item: item, now: now)
            #expect(card.reservesChecksSlot == (result?.passed == 2))
            #expect(card.showsStatusRow == card.reservesChecksSlot)
        }
    }

    @Test func structuredCardAndOmissions() {
        var item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "A title")
        var card = PullRequestPreview.card(item: item, now: now)
        #expect(card.repo == "a/b" && card.number == "3" && card.title == "A title")
        #expect(card.author == nil && !card.draft && card.age == nil)
        #expect(card.checks == nil && card.failing.isEmpty && card.extraFailing == 0)
        #expect(card.labels.isEmpty && card.extraLabels == 0 && card.commentCount == nil && card.tasks == nil)
        item.subtitle = "author"
        item.details = .init(draft: true, commentCount: 2, labels: [
            .init(name: "one", color: "3FB950"), .init(name: "two", color: "#aAbBcC"),
            .init(name: "three", color: "bad"), .init(name: "four"), .init(name: "five")
        ], tasks: .init(done: 2, total: 5))
        item.rowStatus = .init(checks: .init(passed: 8, failed: 5, pending: 1, skipped: 9, failing: ["a", "b", "c", "d", "e"]))
        card = PullRequestPreview.card(item: item, now: now)
        #expect(card.author == "author" && card.draft && card.commentCount == 2 && card.tasks == .init(done: 2, total: 5))
        #expect(card.checks?.state == .failed && card.checks?.passed == 17 && card.checks?.total == 23)
        #expect(card.failing == ["a", "b", "c"] && card.extraFailing == 2)
        #expect(card.labels.map(\.name) == ["one", "two", "three"] && card.extraLabels == 2)
        #expect(card.labels[0].color == RGB(63.0 / 255, 185.0 / 255, 80.0 / 255))
        #expect(card.labels[1].color == RGB(170.0 / 255, 187.0 / 255, 204.0 / 255))
        #expect(card.labels[2].color == nil)
        for (checks, state) in [(PullRequestChecks(passed: 8, pending: 3, skipped: 6), PullRequestPreview.Checks.State.pending),
                                (.init(passed: 12, skipped: 6), .passed)] {
            item.rowStatus = .init(checks: checks)
            card = PullRequestPreview.card(item: item, now: now)
            #expect(card.checks?.state == state && card.checks?.passed == checks.passed + checks.skipped && card.checks?.total == checks.passed + checks.skipped + checks.pending)
            #expect(card.failing.isEmpty && card.extraFailing == 0)
        }
        item.rowStatus = .init(checks: .init(skipped: 2))
        let skipped = PullRequestPreview.card(item: item, now: now)
        #expect(skipped.checks?.passed == 2 && skipped.checks?.state == .skipped)
        for (checks, done, total) in [(PullRequestChecks(passed: 9, skipped: 1), 10, 10),
                                      (.init(passed: 11, failed: 1, skipped: 8), 19, 20),
                                      (.init(passed: 12, skipped: 6), 18, 18),
                                      (.init(passed: 8, failed: 3), 8, 11)] {
            item.rowStatus = .init(checks: checks)
            card = PullRequestPreview.card(item: item, now: now)
            #expect(card.checks?.passed == done && card.checks?.total == total)
        }
        item.subtitle = ""
        item.details = .init(commentCount: 0, labels: [.init(name: "no color"), .init(name: "invalid", color: "GG0000"), .init(name: "signed", color: "+12345")])
        card = PullRequestPreview.card(item: item, now: now)
        #expect(card.author == nil && card.commentCount == nil && card.extraLabels == 0)
        #expect(card.labels.allSatisfy { $0.color == nil })
    }

    @Test func labelTextContrast() throws {
        func label(_ hex: String) throws -> PullRequestPreview.Label {
            let item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR",
                                           details: .init(labels: [.init(name: "label", color: hex)]))
            return try #require(PullRequestPreview.card(item: item, now: now).labels.first)
        }
        func luminance(_ color: RGB) -> Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
        }
        let dark = try label("#2700AF")
        let text = try #require(dark.textColor)
        #expect((luminance(text) + 0.05) / (luminance(RGB(25 / 255, 24 / 255, 23 / 255)) + 0.05) >= 4.5)
        #expect(dark.color == RGB(39 / 255, 0, 175 / 255))
        let original = try #require(dark.color)
        #expect(abs(SpaceTheme.hsl(text).h - SpaceTheme.hsl(original).h) < 0.000001)
        for hex in ["#39d965", "FFFFFF", "F8F8F8"] {
            let bright = try label(hex)
            #expect(bright.textColor == bright.color)
        }
        let invalid = try label("invalid")
        #expect(invalid.color == nil && invalid.textColor == nil)
    }

    @Test func githubAgeBoundaries() {
        for (seconds, age) in [(59.0, "just now"), (60, "1 minute ago"), (120, "2 minutes ago"),
                               (3600, "1 hour ago"), (82800, "23 hours ago"), (86400, "yesterday"),
                               (518400, "6 days ago"), (604800, "1 week ago"), (1209600, "2 weeks ago"),
                               (2592000, "1 month ago"), (5184000, "2 months ago"),
                               (31536000, "1 year ago"), (63072000, "2 years ago"), (-1, "just now")] {
            let item = LiveFolderPluginItem(id: "pr", url: "https://github.com/a/b/pull/3", title: "PR", updatedAt: now.addingTimeInterval(-seconds))
            #expect(PullRequestPreview.card(item: item, now: now).age == age)
        }
    }
}
