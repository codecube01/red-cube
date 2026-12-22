import Testing
@testable import RedCubeCore

@Suite struct HostSourceTests {
    @Test func parsesMessyOutput() {
        #expect(HostSource.parse("a.example.com\r\n\n b.example.com \na.example.com\n") == ["a.example.com", "b.example.com"])
        #expect(HostSource.parse(" \n\r\n") == [])
    }

    @Test func addsSchemeOnlyWhenMissing() {
        #expect(HostSource.url(for: "a.example.com") == "https://a.example.com/")
        #expect(HostSource.url(for: "http://a.example.com/x") == "http://a.example.com/x")
    }
}
