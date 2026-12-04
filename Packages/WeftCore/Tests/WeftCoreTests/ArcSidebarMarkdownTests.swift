import Testing
@testable import WeftCore

@Test func arcMarkdownKeepsLinksInTheirOriginalSpaceAndSection() throws {
    let spaces = ArcSidebarMarkdown.spaces(in: """
    # Arc Data Export
    ## First
    ### Favorites
    - [Account](https://example.org/)
    ### Pinned
    #### Research
    - [Notes](https://example.org/a_(b))
    ### Today
    - <https://example.org/new>
    ## Second
    ### Pinned Tabs
    - Reading
      - https://example.org/read
    - https://example.org/top
    """)
    #expect(spaces.map(\.title) == ["First", "Second"])
    #expect(spaces.first?.favorites == [.link(title: "Account", url: "https://example.org/")])
    #expect(spaces.first?.pinned == [.folder(title: "Research", children: [.link(title: "Notes", url: "https://example.org/a_(b)")])])
    #expect(spaces.first?.today == [.link(title: "https://example.org/new", url: "https://example.org/new")])
    #expect(spaces.last?.pinned == [.folder(title: "Reading", children: [.link(title: "https://example.org/read", url: "https://example.org/read")]),
                                    .link(title: "https://example.org/top", url: "https://example.org/top")])
    #expect(ArcSidebarMarkdown.spaces(in: "A plain document").isEmpty)
}
