const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

let body;
const context = vm.createContext({weft: {localize: key => key, session: {fetch: () => ({status: 200, body})}}});
const plugin = vm.runInContext(`(function() {${fs.readFileSync("resources/live-folder-plugins/github/main.js", "utf8")}\n})()`, context);
const parse = html => {
    body = JSON.stringify({payload: {"pullRequestsChecksRoute.Main": {value: html}}});
    return JSON.parse(JSON.stringify(plugin.checks({url: "https://github.com/example/widget/pull/3"})));
};
const fixture = JSON.parse(fs.readFileSync("Tests/Fixtures/LiveFolders/github-checks-events.json", "utf8"));
assert.deepEqual(parse(fixture.payload["pullRequestsChecksRoute.Main"].value), {
    checks: {passed: 3, failed: 0, pending: 0, skipped: 1, failing: []}
});

const html = ["push", "pull_request"].map((event, index) =>
    `<details class="checks-list-item"><summary> CI on: ${event} <span>3</span> </summary>` +
    ["Build", "Test", "Lint"].map(name =>
        `<div class="checks-list-item"><svg aria-label="This job succeeded"></svg>` +
        `<a class="SideNav-subItem" href="/example/widget/actions/runs/${index + 1}/job/1"><span>${name}</span></a></div>`
    ).join("") + "</details>"
).join("");
assert.deepEqual(parse(html), {
    checks: {passed: 6, failed: 0, pending: 0, skipped: 0, failing: []}
});

function rowStatus(responses, revision = "abc") {
    const url = "https://github.com/example/widget/pull/3";
    context.weft.session.fetch = path => {
        const reply = responses[path.slice(url.length).split("?")[0]];
        return {status: reply ? 200 : 404, url: path, body: JSON.stringify(reply)};
    };
    return JSON.parse(JSON.stringify(plugin.rowStatus({url, revision})));
}
const conflict = {pullRequest: {mergeStateStatus: "DIRTY", headRefOid: "abc"}};
const mixedChecks = {statusRollup: {summary: [
    {state: "SUCCESS", count: 10}, {state: "SKIPPED", count: 1},
    {state: "FAILURE", count: 1}, {state: "EXPECTED", count: 3}, {state: "IN_PROGRESS", count: 1}
]}};
assert.deepEqual(rowStatus({"/page_data/merge_box": conflict, "/page_data/status_checks": mixedChecks}), {
    conflicts: true, checks: {passed: 10, failed: 1, pending: 4, skipped: 1, failing: []}
});
assert.deepEqual(rowStatus({"/page_data/merge_box": conflict}), {conflicts: true});
const clear = {pullRequest: {mergeStateStatus: "CLEAN", headRefOid: "abc"}};
const emptyRollup = {statusRollup: {summary: []}};
assert.deepEqual(rowStatus({"/page_data/merge_box": clear, "/page_data/status_checks": emptyRollup}),
    {conflicts: false, checks: {passed: 0, failed: 0, pending: 0, skipped: 0, failing: []}});
assert.deepEqual(rowStatus({"/page_data/merge_box": {pullRequest: {mergeStateStatus: "UNKNOWN"}}}), {});
assert.deepEqual(rowStatus({"/page_data/merge_box": conflict, "/page_data/status_checks": mixedChecks}, "old"), {headChanged: true});
assert.deepEqual(rowStatus({"/page_data/merge_box": {pullRequest: {mergeStateStatus: "BLOCKED"}},
    "/page_data/status_checks": {statusRollup: {summary: [{state: "UNKNOWN", count: 1}, {state: "SUCCESS", count: 1}]}}
}), {});
assert.deepEqual(rowStatus({"/page_data/merge_box": {pullRequest: {mergeStateStatus: "BLOCKED", mergeable: "MERGEABLE"}}}), {conflicts: false});
assert.deepEqual(rowStatus({"/page_data/status_checks": mixedChecks}).checks.pending, 4);
assert.deepEqual(rowStatus({"/page_data/status_checks": {statusRollup: {}}}), {});
assert.deepEqual(rowStatus({"/checks": fixture}), {}, "jobs alone cannot establish that all required CI passed");
const failingJobs = JSON.parse(fs.readFileSync("Tests/Fixtures/LiveFolders/github-checks-failing.json", "utf8"));
assert.deepEqual(rowStatus({"/checks": failingJobs}).checks, {passed: 0, failed: 2, pending: 1, skipped: 1, failing: ["Build & test", "Lint"]});
context.weft.session.fetch = () => ({status: 200, url: "https://github.com/login", body: JSON.stringify(mixedChecks)});
assert.deepEqual(JSON.parse(JSON.stringify(plugin.rowStatus({url: "https://github.com/example/widget/pull/3"}))), {});
console.log("GitHub checks and sidebar status tests passed");
