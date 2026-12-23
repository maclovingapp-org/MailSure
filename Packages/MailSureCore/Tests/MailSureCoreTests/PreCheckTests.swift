import Testing
@testable import MailSureCore

@Suite struct SyntaxTests {
    @Test(arguments: [
        "anna@example.com", "Anna.Smith+news@Example.COM", " anna@example.com ", "<anna@example.com>",
        "mailto:anna@example.com", "o'brien@example.ie", "a@b.co", "x_y-z@mail.sub.example.org",
    ])
    func acceptsRealAddresses(_ input: String) {
        #expect(EmailSyntax.parse(input) != nil)
    }

    @Test(arguments: [
        "", "anna", "anna@", "@example.com", "anna@example", "anna@@example.com", ".anna@example.com",
        "anna.@example.com", "an..na@example.com", "anna@-example.com", "anna@example-.com", "anna@exa mple.com",
        "anna@example.c", "anna@example.123", "an na@example.com", "anna@example..com",
        String(repeating: "a", count: 65) + "@example.com",
    ])
    func rejectsBrokenAddresses(_ input: String) {
        #expect(EmailSyntax.parse(input) == nil)
    }

    @Test func lowercasesDomainOnly() {
        let address = EmailSyntax.parse("Anna.Smith@Example.COM.")
        #expect(address?.localPart == "Anna.Smith")
        #expect(address?.domain == "example.com")
    }

    @Test func extractsFromPastedText() {
        let text = """
        Anna <anna@example.com>, bob@example.org; ANNA@example.com
        not an address
        "carol@example.net"\tmailto:dave@example.io
        """
        #expect(EmailSyntax.extractAddresses(from: text) == ["anna@example.com", "bob@example.org", "carol@example.net", "dave@example.io"])
    }
}

@Suite struct TypoTests {
    @Test(arguments: [
        ("gmial.com", "gmail.com"), ("gmai.com", "gmail.com"), ("gmail.co", "gmail.com"), ("hotmial.com", "hotmail.com"),
        ("yaho.com", "yahoo.com"), ("outlok.com", "outlook.com"), ("icloud.co", "icloud.com"), ("example.con", "example.com"),
        ("company.nte", "company.net"),
    ])
    func suggestsFixes(_ typo: String, _ fix: String) {
        #expect(TypoSuggester.suggestedDomain(for: typo) == fix)
    }

    @Test(arguments: ["gmail.com", "example.com", "macloving.app", "mail.ru", "proton.me"])
    func leavesCorrectDomainsAlone(_ domain: String) {
        #expect(TypoSuggester.suggestedDomain(for: domain) == nil)
    }

    @Test func suggestionKeepsLocalPart() {
        let address = EmailSyntax.parse("Anna@gmial.com")!
        #expect(TypoSuggester.suggestion(for: address) == "Anna@gmail.com")
    }

    @Test func distance() {
        #expect(TypoSuggester.damerauLevenshtein("gmail", "gmial") == 1)
        #expect(TypoSuggester.damerauLevenshtein("abc", "abc") == 0)
        #expect(TypoSuggester.damerauLevenshtein("", "abc") == 3)
    }
}

@Suite struct ListTests {
    @Test func disposableIncludesSubdomains() {
        #expect(DomainLists.isDisposable("mailinator.com"))
        #expect(DomainLists.isDisposable("eu.mailinator.com"))
        #expect(!DomainLists.isDisposable("example.com"))
        #expect(!DomainLists.isDisposable("com"))
    }

    @Test func roleAccountsIgnoreTagsAndCase() {
        #expect(DomainLists.isRoleAccount("Info"))
        #expect(DomainLists.isRoleAccount("support+tickets"))
        #expect(!DomainLists.isRoleAccount("anna"))
    }

    @Test func preCheckCombinesSignals() {
        let pre = PreCheck.run("info@yopmail.com")
        #expect(pre.isValidSyntax)
        #expect(pre.isDisposable)
        #expect(pre.isRoleAccount)
        #expect(!pre.isFreeProvider)
        #expect(PreCheck.run("anna@gmail.com").isFreeProvider)
        #expect(!PreCheck.run("not-an-address").isValidSyntax)
    }

    @Test func providersThatHideMailboxes() {
        #expect(DomainLists.hidesMailboxes(domain: "yahoo.com", mxHosts: []))
        #expect(DomainLists.hidesMailboxes(domain: "custom.org", mxHosts: ["mta5.am0.yahoodns.net"]))
        #expect(!DomainLists.hidesMailboxes(domain: "gmail.com", mxHosts: ["gmail-smtp-in.l.google.com"]))
    }
}

@Test func everyReasonHasAGuide() {
    for reason in Reason.allCases {
        let guide = reason.guide(domain: "example.com")
        #expect(!guide.meaning.isEmpty)
        #expect(!guide.meaning.contains("—"))
    }
    #expect(Reason.catchAll.guide(domain: "acme.io").meaning.contains("acme.io"))
}
