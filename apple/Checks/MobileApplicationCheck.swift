import Foundation
import Darwin

@main
struct MobileApplicationCheck {
    static func main() throws {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            precondition(condition(), label); checks += 1
        }
        for value in ["http://apply.example.com", "https://user:password@apply.example.com", "https://apply.example.com/private", "https://apply.example.com?token=secret", "https://apply.example.com#secret"] {
            check(MobileApplicationPolicy.serviceURL(value) == nil, "Invalid service origin rejected: \(value)")
        }
        check(MobileApplicationPolicy.serviceURL("https://apply.example.com") != nil, "HTTPS service accepted")
        check(MobileApplicationPolicy.serviceURL("https://apply.example.com/") != nil, "HTTPS root accepted")
        check(MobileApplicationPolicy.serviceURL("https://APPLY.example.com:443/")?.absoluteString == "https://apply.example.com", "Equivalent service origins share one identity")
        check(MobileApplicationPolicy.connectionSetupAddress("") == MobileApplicationPolicy.hostedServiceOrigin, "New setup offers the hosted HTTPS origin")
        check(MobileApplicationPolicy.connectionSetupAddress("https://existing.example") == "https://existing.example", "Existing custom connection is never replaced by the preset")
        check(MobileApplicationPolicy.connectionSetupAddress("https://needs-repair.example/private") == "https://needs-repair.example/private", "An invalid existing address remains visible for explicit repair")
        check(MobileApplicationPolicy.isHostedService(""), "New setup exposes hosted account links")
        check(!MobileApplicationPolicy.isHostedService("https://operator.example"), "Custom services never inherit hosted account claims")
        for provider in PhoneLoginProvider.allCases {
            check(provider.loginURL.absoluteString == MobileApplicationPolicy.hostedServiceOrigin
                  + "/auth/" + provider.rawValue + "/start?return_to=%2Fconnect&native_connect=1",
                  "iPhone provider sign-in opts into same-account connection without a credential in the URL")
        }
        for page in ApplicationServicePage.allCases {
            let link = MobileApplicationPolicy.servicePageURL(page, address: "")
            check(link?.absoluteString == MobileApplicationPolicy.hostedServiceOrigin + "/" + page.rawValue,
                  "Account pages use a fixed HTTPS path without credentials")
        }
        check(MobileApplicationPolicy.servicePageURL(.account, address: "https://service.example?token=secret") == nil,
              "Account links cannot carry an embedded credential or arbitrary query")
        check(MobileApplicationPolicy.servicePageURL(.privacy, address: "https://existing.example")?.host == "existing.example",
              "Service page routing preserves the actual configured origin")
        for value in ["javascript:alert(1)", "file:///tmp/resume.pdf", "http://jobs.example.com/1", "https://localhost/x", "https://192.168.1.1/x", "https://user:pass@jobs.example.com/x"] {
            check(MobileApplicationPolicy.jobURL(value) == nil, "Unsafe job link rejected")
        }
        check(MobileApplicationPolicy.jobURL("https://jobs.example.com/opportunities/1") != nil, "Public HTTPS opportunity accepted")
        func workspaceUsage(jobs: Int, plans: Int, attempts: Int, service: Int) -> ApplicationValue {
            .object(["jobs": .number(Double(jobs)), "plans": .number(Double(plans)),
                     "attempts": .number(Double(attempts)), "remainingServiceAttempts": .number(Double(service))])
        }
        check(CurrentSearchWorkspaceUsage(nil) == nil, "An older workspace without usage cannot authorize a bulk run")
        check(CurrentSearchWorkspaceUsage(.object(["jobs": .number(1.5)])) == nil,
              "Malformed or partial usage cannot authorize bulk preparation")
        let fitting = CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 175, plans: 98, attempts: 475, service: 25))!
        check(fitting.fits(newJobs: 25, candidates: 25) && !fitting.fits(newJobs: 26, candidates: 26),
              "The full 25-job set needs two plans and must fit all four budgets before dispatch")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 176, plans: 98, attempts: 475, service: 25))!.fits(newJobs: 25, candidates: 25),
              "The complete run rejects a saved-job shortage")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 175, plans: 99, attempts: 475, service: 25))!.fits(newJobs: 25, candidates: 25),
              "The complete run rejects a review-plan shortage")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 175, plans: 98, attempts: 476, service: 25))!.fits(newJobs: 25, candidates: 25),
              "The complete run rejects a workspace-attempt shortage")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 175, plans: 98, attempts: 475, service: 24))!.fits(newJobs: 25, candidates: 25),
              "The complete run rejects a service-attempt shortage")
        let twentyOne = CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 179, plans: 98, attempts: 479, service: 21))!
        check(twentyOne.fits(newJobs: 21, candidates: 21),
              "Twenty-one candidates fit only when both the batch of twenty and the final job fit every budget")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 180, plans: 98, attempts: 479, service: 21))!.fits(newJobs: 21, candidates: 21),
              "Twenty saved-job slots do not authorize a twenty-one job run")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 179, plans: 99, attempts: 479, service: 21))!.fits(newJobs: 21, candidates: 21),
              "One review slot does not cover twenty-one jobs")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 179, plans: 98, attempts: 480, service: 21))!.fits(newJobs: 21, candidates: 21),
              "Twenty workspace attempts do not cover twenty-one jobs")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 179, plans: 98, attempts: 479, service: 20))!.fits(newJobs: 21, candidates: 21),
              "Twenty service attempts do not cover twenty-one jobs")
        let finalJob = CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 199, plans: 99, attempts: 499, service: 1))!
        check(finalJob.fits(newJobs: 1, candidates: 1),
              "The twenty-first job can be reviewed when one slot remains in every budget")
        check(!CurrentSearchWorkspaceUsage(workspaceUsage(jobs: 200, plans: 99, attempts: 499, service: 1))!.fits(newJobs: 1, candidates: 1),
              "A capacity drop before the final job blocks that explicit batch")
        for (label, rtl) in [("iOS (Apple)", false), ("iOS (السعودية)", false), ("٢٠٢٦ · مهندس iOS", true),
                             ("2026 · (Software)", false), ("123 · שלום", true), ("42 —", false)] {
            check(MobileApplicationPolicy.startsRightToLeft(label) == rtl,
                  "Public job lines use their first strong character for display")
        }
        func sharedJob(_ link: String, sourceName: String? = "Synthetic board") -> String? {
            MobileApplicationPolicy.jobShareText(title: "مهندس برمجيات", company: "Synthetic\r\nStudio", sourceName: sourceName, link: link)
        }
        check(sharedJob("https://jobs.example.com/posting?jobId=123&utm_source=board#PRIVATE") ==
            "مهندس برمجيات\nSynthetic Studio\nSynthetic board\nhttps://jobs.example.com/posting?jobId=123&utm_source=board",
            "Share keeps the exact public fields, removes fragments and normalizes line breaks")
        check(sharedJob("HTTPS://JOBS.example.com:443/?gh_jid=456&utm_campaign=engineers", sourceName: nil) ==
            "مهندس برمجيات\nSynthetic Studio\nhttps://jobs.example.com/?gh_jid=456&utm_campaign=engineers",
            "Share preserves public identifiers and omits an unknown board")
        check(sharedJob("https://jobs.example.com/posting?jobId=123", sourceName: "Headcount Labs") ==
            "Headcount Labs (https://headcountlabs.com), ODbL 1.0\nhttps://jobs.example.com/posting?jobId=123",
            "A Headcount share contains attribution and the public posting link without employer fields")
        check(sharedJob("https://jobs.example.com/invitations/secret", sourceName: "Headcount Labs") == nil,
            "A Headcount share still rejects a private link")
        check(sharedJob("https://jobs.example.com/%D9%88%D8%B8%D9%8A%D9%81%D8%A9/123") != nil, "Arabic public posting paths can be shared")
        let contactLinks = ["%2B966-50-000-0000", "0500000000", "٠٥٠٠٠٠٠٠٠٠"].map {
            "https://jobs.example.com/postings/role-" + $0
        }
        check(contactLinks.allSatisfy {
            MobileApplicationPolicy.jobURL($0) != nil && sharedJob($0) == nil
                && sharedJob($0, sourceName: "Headcount Labs") == nil
        }, "Decoded Saudi phone contacts cannot be shared from new or historical posting links")
        let contactQueries = ["jobId=0500000000", "utm_campaign=0500000000"].map {
            "https://jobs.example.com/postings/role?" + $0
        }
        check(contactQueries.allSatisfy {
            MobileApplicationPolicy.jobURL($0) != nil && sharedJob($0) == nil
                && sharedJob($0, sourceName: "Headcount Labs") == nil
        }, "Saudi phone contacts in posting or tracking query values cannot be shared")
        for link in [
            "https://jobs.example.com/invitations/secret", "https://jobs.example.com/%63andidates/secret",
            "https://jobs.example.com/applicants/secret", "https://jobs.example.com/password-reset/secret",
            "https://jobs.example.com/jobs/../invitations", "https://jobs.example.com/jobs/a%252Fb",
            "https://jobs.example.com/posting?utm_token=secret", "https://jobs.example.com/posting?utm_email=person.example.com",
            "https://jobs.example.com/posting?source=private%40example.com", "https://jobs.example.com/posting?redirect=https%3A%2F%2Fexample.com",
            "https://jobs.example.com/posting?utm_source=board%0A", "https://jobs.example.com/posting?jobId",
            "https://user:password@jobs.example.com/posting", "https://127.0.0.1/posting", "https://jobs.internal./posting",
        ] {
            check(sharedJob(link) == nil, "Private and ambiguous links do not produce a share payload")
        }
        let linkedInVectors = [
            ("HTTPS://SA.LINKEDIN.COM:443/in/Jos%C3%A9-42/?trk=x#about", "https://www.linkedin.com/in/Jos%C3%A9-42"),
            ("https://linkedin.com/in/سلام", "https://www.linkedin.com/in/%D8%B3%D9%84%D8%A7%D9%85"),
            ("https://www.linkedin.com/in/a+b", "https://www.linkedin.com/in/a%2Bb"),
            ("https://www.linkedin.com/in/a%3Fb", "https://www.linkedin.com/in/a%3Fb"),
            ("https://linkedin.com/in/alice%2Dsmith", "https://www.linkedin.com/in/alice-smith"),
            ("https://www.linkedin.com/in/a%23b/", "https://www.linkedin.com/in/a%23b"),
            ("https://abc.linkedin.com/in/profile-42/?tracking=discarded", "https://www.linkedin.com/in/profile-42")
        ]
        for (input, expected) in linkedInVectors {
            check(MobileApplicationPolicy.linkedInProfileURL(input)?.absoluteString == expected, "LinkedIn links share a canonical HTTPS profile URL")
            check(MobileApplicationPolicy.linkedInProfileURL(expected)?.absoluteString == expected, "Canonical LinkedIn links are stable")
        }
        check(MobileApplicationPolicy.linkedInProfileURL("https://www.linkedin.com/in/" + String(repeating: "س", count: 400)) == nil,
              "A short Unicode input cannot expand beyond the supported canonical URL length")
        let boundedUnicode = MobileApplicationPolicy.linkedInProfileURL("https://www.linkedin.com/in/" + String(repeating: "س", count: 300))!
        check(MobileApplicationPolicy.linkedInProfileURL(boundedUnicode.absoluteString) == boundedUnicode,
              "An accepted long Unicode URL remains valid on service readback")
        for suffix in ["a%2Fb", "a%5Cb", "a%252Fb", "a%20b", "a%C2%A0b", "%2E", "..", "a%FF", "a%", "a%0Ab", "a%7Fb", "a%C2%85b", "a/b", "a//", "", "a b", "a\u{00a0}b", "a%E2%80%AEb", "a\u{200b}b", "a\u{200d}b"] {
            check(MobileApplicationPolicy.linkedInProfileURL("https://www.linkedin.com/in/" + suffix) == nil,
                  "LinkedIn slugs reject ambiguous, malformed or invisible path data")
        }
        for input in ["http://www.linkedin.com/in/person", "https://user@linkedin.com/in/person", "https://linkedin.com:444/in/person",
                      "https://www.linkedin.com.evil.example/in/person", "https://linkedin.com/company/person", "https://abcd.linkedin.com/in/person",
                      "https://www.linkedin.com/in/person?x=%0A", "https://www.linkedin.com/in/person#%FF", " https://www.linkedin.com/in/person",
                      "https://www.linkedin.com/in/person\\other", "https://%6cinkedin.com/in/person", "https://www.linkedin.com/in/person?tracking=\u{202e}"] {
            check(MobileApplicationPolicy.linkedInProfileURL(input) == nil, "LinkedIn profile boundary rejects unsafe hosts, paths and encoded controls")
        }
        let linkedInSearch = MobileApplicationPolicy.linkedInJobSearchURL(keywords: "C++ & design", location: "الرياض, SA")!
        let searchParts = URLComponents(url: linkedInSearch, resolvingAgainstBaseURL: false)!
        check(searchParts.host == "www.linkedin.com" && searchParts.path == "/jobs/search/", "LinkedIn search uses a fixed public destination")
        check(searchParts.queryItems == [URLQueryItem(name: "keywords", value: "C++ & design"), URLQueryItem(name: "location", value: "الرياض, SA")],
              "LinkedIn handoff carries only exact user-entered keyword and location values")
        check(MobileApplicationPolicy.linkedInJobSearchURL(keywords: "", location: "")?.absoluteString == "https://www.linkedin.com/jobs/search/",
              "Empty LinkedIn search does not add profile or tracking fields")
        check(MobileApplicationPolicy.linkedInJobSearchURL(keywords: String(repeating: "x", count: 121), location: "") == nil,
              "External search keeps the same bounded keyword field")
        let pdf = SyntheticPDF.onePage
        check(MobileApplicationPolicy.resumeError(pdf, filename: "Resume.pdf") == nil, "PDF accepted")
        check(MobileApplicationPolicy.resumeError(Data("not a PDF".utf8), filename: "Resume.pdf") != nil, "Mismatched bytes rejected")
        check(MobileApplicationPolicy.resumeError(Data("%PDF-123".utf8), filename: "Resume.pdf") != nil, "A signature-only file cannot become a readable CV")
        check(MobileApplicationPolicy.resumeError(Data(repeating: 1, count: 5 * 1024 * 1024 + 1), filename: "Resume.pdf") != nil, "Oversize rejected")
        for name in ["../Resume.pdf", "folder\\Resume.pdf", ".Resume.pdf", "Resume:copy.pdf", "Resume.docx"] {
            check(MobileApplicationPolicy.resumeError(pdf, filename: name) != nil, "Unsafe filename rejected")
        }
        let good: [String: ApplicationValue] = ["state": .string("confirmed"), "provider": .string("lever"),
                                               "applicationId": .string("receipt-123"), "evidenceMode": .string("live")]
        check(MobileApplicationPolicy.isVerified(good), "Documented live receipt accepted")
        var malformed = good; malformed.removeValue(forKey: "applicationId")
        check(!MobileApplicationPolicy.isVerified(malformed), "Missing receipt never verifies")
        malformed = good; malformed["applicationId"] = .string(" \n ")
        check(!MobileApplicationPolicy.isVerified(malformed), "Blank receipt never verifies")
        malformed = good; malformed["provider"] = .string("manual")
        check(!MobileApplicationPolicy.isVerified(malformed), "Manual note never verifies")
        malformed = good; malformed["state"] = .string("dispatching")
        check(!MobileApplicationPolicy.isVerified(malformed), "Dispatch never verifies")
        malformed = good; malformed.removeValue(forKey: "evidenceMode")
        check(!MobileApplicationPolicy.isVerified(malformed), "Unknown evidence mode fails closed")
        var testReceipt = good; testReceipt["evidenceMode"] = .string("test")
        var legacyReceipt = good; legacyReceipt.removeValue(forKey: "applicationId")
        var preparedReceipt = good; preparedReceipt["state"] = .string("ready")
        let displayCases: [([String: ApplicationValue], String, String)] = [
            (good, "confirmed", "Confirmed"), (testReceipt, "confirmed", "Test receipt"),
            (legacyReceipt, "uncertain", "Needs verification"), (malformed, "uncertain", "Needs verification"),
            (preparedReceipt, "ready", "Prepared draft")
        ]
        for (receipt, expectedState, expectedLabel) in displayCases {
            check(MobileApplicationPolicy.displayState(receipt) == expectedState
                && MobileApplicationPolicy.stateTitle(MobileApplicationPolicy.displayState(receipt),
                    test: receipt["evidenceMode"]?.string == "test") == expectedLabel,
                "Receipt display state preserves prepared, uncertain, live and test distinctions")
        }
        check(MobileApplicationPolicy.stateTitle("confirmed", test: true) == "Test receipt", "Test receipts stay labeled")
        check(MobileApplicationPolicy.stateTitle("uncertain") == "Needs verification", "Uncertainty is visible")
        check(MobileApplicationPolicy.stateTitle("ready") == "Prepared draft", "A prepared draft never claims submission")
        check(MobileApplicationPolicy.stateTitle("cancelled") == "Stopped", "A stop stays distinct from a receipt that needs verification")
        let stoppedBeforeSend: [String: ApplicationValue] = ["state": .string("cancelled"), "dispatchCount": .number(0)]
        var stoppedAfterSend = stoppedBeforeSend
        stoppedAfterSend["dispatchCount"] = .number(1)
        stoppedAfterSend["dispatchedAt"] = .string("2026-12-01T00:00:00Z")
        var countedButTimestamped = stoppedBeforeSend
        countedButTimestamped["dispatchedAt"] = .string("2026-12-01T00:00:00Z")
        let omittedCount: [String: ApplicationValue] = ["state": .string("cancelled")]
        let uncertainUnsent: [String: ApplicationValue] = ["state": .string("uncertain"), "dispatchCount": .number(0)]
        check(MobileApplicationPolicy.stoppedBeforeSend(stoppedBeforeSend)
              && !MobileApplicationPolicy.stoppedBeforeSend(stoppedAfterSend)
              && !MobileApplicationPolicy.stoppedBeforeSend(countedButTimestamped)
              && !MobileApplicationPolicy.stoppedBeforeSend(omittedCount)
              && !MobileApplicationPolicy.stoppedBeforeSend(uncertainUnsent)
              && !MobileApplicationPolicy.stoppedBeforeSend(preparedReceipt),
              "Only an explicit zero-dispatch stop says the application was never sent")
        let productionStop: [String: ApplicationValue] = [
            "state": .string("cancelled"), "dispatchCount": .number(0), "dispatchedAt": .null,
            "error": .object(["code": .string("stopped"), "message": .string(MobileApplicationPolicy.stoppedBeforeSendMessage)])
        ]
        let cooldown = "The provider rejected the earlier request for rate limiting. Its queued retry was stopped; the cooldown still applies."
        var confirmedStop = stoppedBeforeSend
        confirmedStop["confirmedAt"] = .string("2026-12-01T00:00:00Z")
        var providerReceipt = stoppedBeforeSend
        providerReceipt["applicationId"] = .string("provider-receipt-1")
        var historicalID = stoppedBeforeSend
        historicalID["applicationId"] = .string("projected-id")
        historicalID["_careerHistoricalApplicationId"] = .bool(true)
        check(MobileApplicationPolicy.stoppedBeforeSend(productionStop)
              && !MobileApplicationPolicy.showsStoppedBeforeSendSentence(productionStop, renderedReason: MobileApplicationPolicy.stoppedBeforeSendMessage)
              && !MobileApplicationPolicy.showsStoppedBeforeSendSentence(productionStop, renderedReason: "\u{2068}" + MobileApplicationPolicy.stoppedBeforeSendMessageArabic + "\u{2069}")
              && MobileApplicationPolicy.showsStoppedBeforeSendSentence(stoppedBeforeSend, renderedReason: "")
              && MobileApplicationPolicy.showsStoppedBeforeSendSentence(stoppedBeforeSend, renderedReason: "   ")
              && MobileApplicationPolicy.showsStoppedBeforeSendSentence(stoppedBeforeSend, renderedReason: cooldown)
              && !MobileApplicationPolicy.saysStoppedBeforeSend(cooldown)
              && !MobileApplicationPolicy.stoppedBeforeSend(confirmedStop)
              && !MobileApplicationPolicy.showsStoppedBeforeSendSentence(confirmedStop, renderedReason: "")
              && !MobileApplicationPolicy.stoppedBeforeSend(providerReceipt)
              && MobileApplicationPolicy.stoppedBeforeSend(historicalID),
              "A rendered stop reason is not repeated, a cooldown stays distinct, and a receipt or confirmation time is not called never sent")
        for field in ["dispatchedAt", "confirmedAt", "applicationId"] {
            var malformedStop = stoppedBeforeSend
            malformedStop[field] = .object(["unexpected": .string("value")])
            check(MobileApplicationPolicy.displayState(malformedStop) == "uncertain"
                  && !MobileApplicationPolicy.stoppedBeforeSend(malformedStop)
                  && !MobileApplicationPolicy.showsStoppedBeforeSendSentence(malformedStop, renderedReason: "")
                  && !MobileApplicationPolicy.showsRenderedReason(malformedStop, renderedReason: MobileApplicationPolicy.stoppedBeforeSendMessage)
                  && !MobileApplicationPolicy.showsRenderedReason(malformedStop, renderedReason: "\u{2068}" + MobileApplicationPolicy.stoppedBeforeSendMessageArabic + "\u{2069}")
                  && !MobileApplicationPolicy.receiptIsSettled(malformedStop),
                  "Malformed \(field) cannot assert no dispatch or settle a stopped attempt")
        }
        check(MobileApplicationPolicy.showsRenderedReason(stoppedBeforeSend, renderedReason: MobileApplicationPolicy.stoppedBeforeSendMessage)
              && MobileApplicationPolicy.showsRenderedReason(stoppedBeforeSend, renderedReason: MobileApplicationPolicy.stoppedBeforeSendMessageArabic)
              && MobileApplicationPolicy.showsRenderedReason(stoppedBeforeSend, renderedReason: cooldown),
              "Valid stops retain their original reason or distinct provider explanation")
        var malformedHistoricalID = historicalID
        malformedHistoricalID["applicationId"] = .object(["unexpected": .string("value")])
        check(MobileApplicationPolicy.displayState(malformedHistoricalID) == "uncertain"
              && !MobileApplicationPolicy.stoppedBeforeSend(malformedHistoricalID),
              "A historical ID marker cannot turn malformed receipt evidence into a no-dispatch claim")
        var malformedDate = stoppedBeforeSend
        malformedDate["dispatchedAt"] = .string("not-a-date")
        check(MobileApplicationPolicy.displayState(malformedDate) == "uncertain"
              && !MobileApplicationPolicy.stoppedBeforeSend(malformedDate),
              "Invalid receipt timestamp text remains uncertain")
        var malformedConfirmed = good
        malformedConfirmed["confirmedAt"] = .object(["unexpected": .string("value")])
        check(!MobileApplicationPolicy.isVerified(malformedConfirmed)
              && MobileApplicationPolicy.displayState(malformedConfirmed) == "uncertain"
              && !MobileApplicationPolicy.receiptIsSettled(malformedConfirmed),
              "A confirmed state with malformed timestamp evidence is not a verified provider receipt")
        check(MobileApplicationPolicy.receiptIsSettled(good) && MobileApplicationPolicy.receiptIsSettled(testReceipt),
              "Verified live and test receipts settle a batch")
        check(MobileApplicationPolicy.receiptIsSettled(["state": .string("rejected")])
              && MobileApplicationPolicy.receiptIsSettled(["state": .string("cancelled")]),
              "A rejection or stop settles a batch without pretending to be a provider receipt")
        var historicalReceipt = good; historicalReceipt["_careerHistoricalApplicationId"] = .bool(true)
        let unsettled = [legacyReceipt, historicalReceipt, preparedReceipt, malformed]
            + ["ready", "dispatching", "uncertain", "rate_limited", "blocked", "unknown"].map { state -> [String: ApplicationValue] in
                var row = good; row["state"] = .string(state); return row
            }
        check(unsettled.allSatisfy { !MobileApplicationPolicy.receiptIsSettled($0) },
              "Needs verification, pending, blocked and unknown rows keep the next batch waiting")
        func receipt(_ id: String, at createdAt: String, state: String, resume: String) -> [String: ApplicationValue] {
            ["id": .string(id), "attemptId": .string(id), "createdAt": .string(createdAt), "state": .string(state),
             "resumeName": .string(resume), "profileRevision": .number(7)]
        }
        let late = receipt("late", at: "2026-12-03T02:00:00Z", state: "confirmed", resume: "CV-B.pdf")
        let tieLow = receipt("aaa", at: "2026-12-03T01:00:00Z", state: "dispatching", resume: "CV-A.pdf")
        let tieHigh = receipt("zzz", at: "2026-12-03T01:00:00Z", state: "uncertain", resume: "CV-A.pdf")
        let early = receipt("early", at: "2026-12-02T01:00:00Z", state: "rejected", resume: "CV-A.pdf")
        var undated = receipt("undated", at: "2026-12-03T01:00:00Z", state: "ready", resume: "CV-A.pdf")
        undated.removeValue(forKey: "createdAt")
        let serviceOrder = [early, tieHigh, tieLow, undated, late]
        let shown = MobileApplicationPolicy.receiptDisplayOrder(serviceOrder)
        check(shown.compactMap { $0["id"]?.string } == ["late", "aaa", "zzz", "early", "undated"],
              "A late receipt stays first and equal timestamps keep ascending attempt IDs")
        check(shown.compactMap { $0["id"]?.string } != serviceOrder.reversed().compactMap { $0["id"]?.string },
              "Reversing the workspace list is not the receipt order")
        var replaced = tieLow
        replaced["state"] = .string("confirmed")
        replaced["resumeName"] = .string("CV-B.pdf")
        replaced["profileRevision"] = .number(8)
        let reopened = MobileApplicationPolicy.receiptDisplayOrder([late, replaced, tieHigh, early])
        check(reopened.compactMap { $0["id"]?.string } == ["late", "aaa", "zzz", "early"]
            && reopened[1]["state"]?.string == "confirmed"
            && ApplicationCVDetails(attempt: reopened[1]).resumeName == "CV-B.pdf"
            && ApplicationCVDetails(attempt: reopened[1]).profileRevision == 8,
              "A status and CV replacement keeps the same attempt in place")
        let samePlain = receipt("aaa", at: "2026-12-03T00:30:00Z", state: "confirmed", resume: "CV-B.pdf")
        let sameOffset = receipt("mmm", at: "2026-12-02T21:30:00-03:00", state: "uncertain", resume: "CV-A.pdf")
        let sameMillis = receipt("zzz", at: "2026-12-03T00:30:00.000Z", state: "dispatching", resume: "CV-A.pdf")
        let earlierUTC = receipt("early-utc", at: "2026-12-03T00:00:00.000Z", state: "ready", resume: "CV-A.pdf")
        let acrossMidnight = MobileApplicationPolicy.receiptDisplayOrder([earlierUTC, sameOffset, sameMillis, samePlain])
        check(acrossMidnight.compactMap { $0["id"]?.string } == ["aaa", "mmm", "zzz", "early-utc"],
              "An offset after midnight stays with its UTC instant, ahead of an earlier UTC row")
        let historicalCV: [String: ApplicationValue] = ["resumeName": .string("CV-A.pdf"), "profileRevision": .number(7)]
        let historicalDetails = ApplicationCVDetails(attempt: historicalCV)
        check(historicalDetails.resumeName == "CV-A.pdf" && historicalDetails.profileRevision == 7,
              "Attempt details use the immutable reviewed filename and profile revision")
        let reviewedDetails = ApplicationCVDetails(reviewItem: ["resume": .object(["name": .string("سيرة-أ.PDF")])],
                                                  plan: ["profileRevision": .number(0)])
        check(reviewedDetails.resumeName == "سيرة-أ.PDF" && reviewedDetails.profileRevision == 0,
              "Review details preserve an original Unicode filename and an explicit zero revision")
        var arabicDigitsLocale = Locale.Components(languageCode: "ar")
        arabicDigitsLocale.numberingSystem = Locale.NumberingSystem("arab")
        let englishSize = ApplicationCVDetails.sizeText(1_500_000, locale: Locale(identifier: "en"))
        let arabicSize = ApplicationCVDetails.sizeText(1_500_000, locale: Locale(components: arabicDigitsLocale))
        check(englishSize == 1_500_000.formatted(.byteCount(style: .file).locale(Locale(identifier: "en"))),
              "English CV size uses the file byte-count format")
        check(arabicSize?.unicodeScalars.contains { (0x0660...0x0669).contains($0.value) } == true
              && arabicSize?.unicodeScalars.contains { (0x0030...0x0039).contains($0.value) } != true,
              "Arabic-Indic CV size uses Arabic-Indic digits")
        check(ApplicationCVDetails.sizeText(-1, locale: Locale(identifier: "en")) == nil,
              "A negative CV size is not shown")
        let oldDetails = ApplicationCVDetails(attempt: ["profile": .object(["resume": .object(["name": .string("Current-B.pdf")])])])
        check(oldDetails.resumeName == nil && oldDetails.profileRevision == nil,
              "Missing historical metadata never falls back to a nested current profile or revision zero")
        for invalid in [ApplicationValue.null, .bool(true), .number(1), .string(""), .string(" CV-A.pdf"), .string("CV-A.pdf "),
             .string("../CV-A.pdf"), .string("folder\\CV-A.pdf"), .string("CV:A.pdf"), .string(".CV-A.pdf"),
             .string("CV-A.txt"), .string("CV\nA.pdf"), .string("CV\u{007f}A.pdf"), .string(String(repeating: "x", count: 177) + ".pdf"),
             .string(String(repeating: "😀", count: 89) + ".pdf")] {
            check(ApplicationCVDetails(attempt: ["resumeName": invalid, "profileRevision": .number(7)]).resumeName == nil,
                  "Unsafe or malformed historical filename is not rendered as a recorded CV")
        }
        for invalid in [ApplicationValue.null, .bool(true), .string("7"), .number(-1), .number(1.5), .number(.infinity)] {
            check(ApplicationCVDetails(attempt: ["resumeName": .string("CV-A.pdf"), "profileRevision": invalid]).profileRevision == nil,
                  "Only a supplied nonnegative integer becomes a profile version")
        }
        check(ApplicationCVDetails(attempt: ["resumeName": .string(String(repeating: "x", count: 176) + ".pdf")]).resumeName != nil,
              "A recorded PDF filename accepts the exact 180 UTF-16-unit boundary")
        let validManualNames: [String?] = [nil, "", "سيرة ذاتية.pdf", "CV-A.txt", ".private-note", String(repeating: "x", count: 180)]
        for name in validManualNames {
            check(MobileApplicationPolicy.manualResumeNameIsValid(name), "A bounded self-entered filename note does not pretend to validate a PDF")
        }
        for name in ["/Users/example/CV.pdf", "folder\\CV.pdf", "CV:copy.pdf", "CV\tcopy.pdf", "CV\u{007f}.pdf", String(repeating: "x", count: 181)] {
            check(!MobileApplicationPolicy.manualResumeNameIsValid(name), "Manual filename notes reject full paths, controls and overlong values")
        }
        for state in ["ready", "dispatching", "uncertain", "rate_limited", "rejected", "blocked", "cancelled"] {
            var named = good; named["state"] = .string(state); named["resumeName"] = .string("CV-A.pdf"); named["profileRevision"] = .number(7)
            check(!MobileApplicationPolicy.isVerified(named), "A recorded CV filename cannot turn a non-confirmed state into a receipt")
        }
        let job = "https://jobs.lever.co/example/00000000-0000-4000-8000-000000000001"
        check(MobileApplicationPolicy.jobIdentity(job) == MobileApplicationPolicy.jobIdentity(job + "/apply?utm_source=link#top"),
              "Application URL variants preserve duplicate identity")
        let posting = "https://jobs.example.com/roles/designer"
        let tracked = posting + "?utm_source=mail&gclid=abc&fbclid=def&lever-source=email#apply"
        let reversed = posting + "?b=2&a=1"
        let forward = posting + "?a=1&b=2"
        check(MobileApplicationPolicy.savedPresentationIdentity(tracked) == MobileApplicationPolicy.savedPresentationIdentity(posting),
              "Tracking parameters and a fragment do not create a second saved identity")
        check(MobileApplicationPolicy.jobIdentity(tracked) != MobileApplicationPolicy.jobIdentity(posting),
              "A lever attribution parameter stays distinct for an application choice")
        check(MobileApplicationPolicy.savedPresentationIdentity(reversed) == MobileApplicationPolicy.savedPresentationIdentity(forward),
              "The same query in another order is one saved identity")
        check(MobileApplicationPolicy.jobIdentity(reversed) != MobileApplicationPolicy.jobIdentity(forward),
              "Query order stays distinct for an application choice")
        check(MobileApplicationPolicy.jobIdentity(posting) != MobileApplicationPolicy.jobIdentity("https://jobs.example.com/roles/researcher"),
              "Two roles with different links stay distinct even when their titles match")
        let local: [String: ApplicationValue] = ["id": .string("local-a"), "url": .string(reversed), "title": .string("Designer"),
                                                  "company": .string("Synthetic employer"), "localOnly": .bool(true),
                                                  "sourceName": .string("Board A"), "checkedAt": .string("2026-11-21T18:00:00Z")]
        let linked: [String: ApplicationValue] = ["id": .string("remote-a"), "url": .string(forward), "title": .string("Designer"),
                                                   "company": .string("Synthetic employer")]
        let merged = ApplicationJobMerge(remote: [linked], local: [local], selected: ["local-a"],
                                          answers: ["local-a": ["note": .string("Private follow-up note")]])
        check(merged.jobs.count == 2 && Set(merged.jobs.compactMap { $0["id"]?.string }) == ["remote-a", "local-a"],
              "A reordered query does not replace the saved application link")
        check(merged.selected == ["local-a"] && merged.answers["local-a"]?["note"]?.string == "Private follow-up note"
              && merged.answers["remote-a"] == nil && merged.jobs.first { $0["id"]?.string == "local-a" }?["sourceName"]?.string == "Board A",
              "The private answer and source stay on the selected saved link")
        let other: [String: ApplicationValue] = ["id": .string("local-b"), "url": .string("https://jobs.example.com/roles/researcher"),
                                                  "title": .string("Designer"), "company": .string("Synthetic employer"), "localOnly": .bool(true)]
        let separate = ApplicationJobMerge(remote: [linked], local: [other], selected: ["local-b"], answers: [:])
        check(separate.jobs.count == 2 && Set(separate.jobs.compactMap { $0["id"]?.string }) == ["remote-a", "local-b"],
              "A same-title role with a different link remains beside the linked copy")
        var record = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(local))
        record.stage = .applied; record.appliedElsewhere = true; record.note = "Private follow-up note"; record.followUpOn = "2026-12-20"
        let relaunched = try JSONDecoder().decode(PhoneOpportunityRecord.self, from: JSONEncoder().encode(record))
        check(relaunched.note == "Private follow-up note" && relaunched.stage == .applied && relaunched.followUpOn == "2026-12-20"
              && relaunched.activeFollowUp == "2026-12-20" && relaunched.identity == MobileApplicationPolicy.jobIdentity(forward),
              "Relaunch keeps the note, stage and reminder on the linked identity")
        check(PhoneRecordJob(other).identity != relaunched.identity, "The other same-title role does not receive this reminder")
        var unfinished = PhoneRecordDraft()
        unfinished.note = "ملاحظة غير محفوظة"; unfinished.stage = .interview; unfinished.followUpOn = "2026-12-20"
        let staleIdentity = posting + "?b=2&a=1"
        let staleJob = PhoneRecordJob(["url": .string(staleIdentity), "title": .string("Designer"), "company": .string("Synthetic employer")])
        let stale = PhoneRecordDraftCheckpoint(scope: PhoneRecordScope(), identity: staleIdentity, job: staleJob, recordID: nil, revision: nil, draft: unfinished)
        check(!stale.valid, "An older query order is not a current checkpoint until the saved file is read")
        var saved = PhoneApplicationState(); saved.recordDrafts = [stale]
        let opened = try JSONDecoder().decode(PhoneApplicationState.self, from: JSONEncoder().encode(saved))
        let recovered = opened.recordDrafts[0]
        check(recovered.valid && recovered.identity == staleJob.identity && recovered.draft.note == unfinished.note
              && recovered.draft.stage == .interview && recovered.draft.followUpOn == "2026-12-20",
              "Reading the phone draft keeps the unfinished Arabic note, stage and reminder on the current identity")
        let wrong = PhoneRecordDraftCheckpoint(scope: PhoneRecordScope(), identity: "https://jobs.example.com/roles/researcher",
                                                job: staleJob, recordID: nil, revision: nil, draft: unfinished)
        var blocked = PhoneApplicationState(); blocked.recordDrafts = [wrong]
        check((try? JSONDecoder().decode(PhoneApplicationState.self, from: JSONEncoder().encode(blocked))) == nil,
              "A checkpoint for a different posting still blocks replacement of the saved draft")
        check(PhoneSavedComparisonFacts.stage(activeRecords: 0, recorded: nil) == nil,
              "A saved bookmark with no private record does not invent a Saved stage")
        check(PhoneSavedComparisonFacts.stage(activeRecords: 1, recorded: .saved) == .saved,
              "An explicit Saved stage remains distinct from a missing record")
        check(PhoneSavedComparisonFacts.stage(activeRecords: 1, recorded: .interview) == .interview
              && PhoneSavedComparisonFacts.stage(activeRecords: 2, recorded: .offer) == nil,
              "One recorded stage is shown, and conflicting records stay unresolved")
        var profile = PhoneApplicationProfile()
        check([profile.firstName, profile.lastName, profile.email, profile.phone, profile.city, profile.country,
               profile.headline, profile.skills, profile.targetRoles, profile.targetCountries, profile.website, profile.linkedin, profile.resumeName].allSatisfy(\.isEmpty)
                && profile.resumeData == nil && profile.resumeSize == nil && profile.resumeSHA256 == nil,
              "New applicants have no personal name, contact, location, profession, link or CV defaults")
        check(profile.experienceLevel == "any" && profile.remote && profile.hybrid && profile.onsite,
              "New applicants have no assumed career stage or restricted work mode")
        profile.firstName = " Example "; profile.lastName = " Applicant "
        profile.skills = "Swift, Kotlin"; profile.resumeName = "Resume.pdf"; profile.resumeData = pdf; profile.resumeChanged = true
        let payload = profile.payload()
        check(payload["firstName"]?.string == "Example", "Trim applicant names")
        check(payload["skills"]?.array.count == 2, "Explicit skills carried")
        check(payload["resume"]?.object["dataBase64"]?.string == pdf.base64EncodedString(), "Exact CV bytes retained")
        var multilingual = PhoneApplicationProfile()
        multilingual.skills = " Swift، Kotlin, العربية ، Swift "
        multilingual.targetRoles = "محاسب، محلل بيانات,,\u{00a0}مصمم\u{00a0}، محاسب"
        multilingual.targetCountries = " sa ، US, ae "
        let multilingualPayload = multilingual.payload()
        check(multilingualPayload["skills"]?.array.compactMap(\.string) == ["Swift", "Kotlin", "العربية", "Swift"],
              "Mixed comma skills preserve order and existing duplicate semantics")
        check(multilingualPayload["targetRoles"]?.array.compactMap(\.string) == ["محاسب", "محلل بيانات", "مصمم", "محاسب"],
              "Arabic target roles trim whitespace and skip empty items without merging roles")
        check(multilingualPayload["targetCountries"]?.array.compactMap(\.string) == ["SA", "US", "AE"],
              "Either comma separates normalized target countries")
        check(multilingual.targetRoleShortcuts == ["محاسب", "محلل بيانات", "مصمم"],
              "Search shortcuts split either comma and deduplicate in first-seen order")
        check(MobileApplicationPolicy.profileListItems(" ، , \u{00a0}، ").isEmpty,
              "Whitespace and either comma alone do not create profile entries")
        let multilingualDraft = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(multilingual))
        check(multilingualDraft == multilingual, "Parsing for sharing leaves the original phone draft spelling unchanged")
        profile.resumeChanged = false
        check(profile.payload()["resume"] == nil, "Unchanged CV metadata cannot substitute bytes")
        profile.resumeRemoved = true
        check(profile.payload()["resume"] == .null, "Explicit removal is distinct from omission")
        let roundtrip = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(profile))
        check(roundtrip == profile, "Private draft preserves its fields")
        profile.linkedin = "https://www.linkedin.com/in/example-profile"
        let linkedInRoundtrip = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(profile))
        check(linkedInRoundtrip == profile, "A LinkedIn link persists with existing draft and CV fields")
        check(profile.payload()["linkedin"] == nil, "Unknown older services do not receive the new profile key")
        check(profile.payload(includeLinkedIn: true)["linkedin"]?.string == profile.linkedin, "Confirmed support includes the exact LinkedIn profile field")
        profile.linkedin = ""
        check(profile.payload(includeLinkedIn: true)["linkedin"] == .string(""), "An explicit empty field can clear a previously saved profile link")
        var oldProfile = try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as! [String: Any]
        oldProfile.removeValue(forKey: "linkedin")
        let migrated = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONSerialization.data(withJSONObject: oldProfile))
        check(migrated == profile, "Older stored profiles migrate without losing identity, preferences or CV data")
        oldProfile["linkedin"] = NSNull()
        var malformedLinkRejected = false
        do { _ = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONSerialization.data(withJSONObject: oldProfile)) }
        catch { malformedLinkRejected = true }
        check(malformedLinkRejected, "A corrupt present LinkedIn draft is preserved rather than silently erased")
        let encoded = try JSONEncoder().encode(good)
        let decoded = try JSONDecoder().decode([String: ApplicationValue].self, from: encoded)
        check(decoded == good, "Receipt codec roundtrip")
        profile.updateFromServer(["firstName": .string("Updated"), "resume": .object(["name": .string("Other.pdf")])])
        check(profile.resumeData == nil && !profile.resumeChanged && profile.resumeName == "Other.pdf", "Server CV metadata clears stale local bytes")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("career-pdf-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Exact.pdf")
        try pdf.write(to: file)
        let selected = try MobileApplicationPolicy.readResume(at: file)
        try Data("%PDF-1.4\nchanged original\n%%EOF".utf8).write(to: file)
        check(selected == pdf, "Selected PDF is an owned snapshot after original file changes")
        try profile.selectResume(selected, filename: "Exact.pdf")
        check(profile.resumeSize == selected.count && profile.resumeSHA256?.count == 64, "Selected bytes determine size and fingerprint")
        let previousPDF = profile
        var invalidRejected = false
        do { try profile.selectResume(Data("invalid".utf8), filename: "Invalid.pdf") } catch { invalidRejected = true }
        check(invalidRejected && profile == previousPDF, "Rejected replacement keeps the previous PDF bytes, filename and fingerprint intact")
        for name in ["CV\u{0001}.pdf", "CV\n.pdf", "CV\t.pdf", "CV\u{007f}.pdf"] {
            var controlRejected = false
            do { try profile.selectResume(pdf, filename: name) } catch { controlRejected = true }
            check(controlRejected && profile == previousPDF
                && MobileApplicationPolicy.resumeError(pdf, filename: name) == "Use a short PDF filename without path characters.",
                "A control character in a new PDF filename keeps the previous CV")
        }
        check(MobileApplicationPolicy.resumeError(pdf, filename: "سيرة.pdf") == nil, "An Arabic PDF filename remains selectable")
        for value in 0...0x9f {
            let name = "CV" + String(Unicode.Scalar(value)!) + "سيرة.pdf"
            let error = MobileApplicationPolicy.resumeError(pdf, filename: name)
            if value < 0x20 || value == 0x7f || value == 0x2f || value == 0x3a || value == 0x5c {
                check(error == "Use a short PDF filename without path characters.", "Selection rejects the same C0, DEL, and path scalar the service rejects")
            } else {
                check(error == nil, "Selection accepts the scalar the hosted résumé validator accepts")
            }
        }
        let marks = ["\u{061C}", "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"]
        for mark in marks {
            for name in ["سيرة" + mark + ".pdf", mark + "سيرة.pdf", "CV-" + mark + "سيرة.pdf"] {
                check(MobileApplicationPolicy.resumeError(pdf, filename: name) == nil, "An Arabic filename with a directional mark stays selectable")
                var selected = previousPDF
                try selected.selectResume(pdf, filename: name)
                check(selected.resumeName == name && selected.resumeData == pdf && profile == previousPDF,
                      "Selecting an Arabic directional filename stores that name and leaves the previous CV in place")
            }
        }
        let historicalName = "سيرة-\u{200F}سابقة.pdf"
        let historical = ApplicationCVDetails(attempt: ["resumeName": .string(historicalName), "profileRevision": .number(3)])
        check(historical.resumeName == historicalName, "A saved historical Arabic filename with a directional mark stays readable")
        var stored = PhoneApplicationProfile()
        try stored.selectResume(pdf, filename: historicalName)
        let reloaded = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(stored))
        check(reloaded.resumeName == historicalName && reloaded.resumeData == pdf,
              "Reloading a saved phone draft keeps the Arabic filename and its PDF bytes")
        let serviceSpaces = (UInt32(0)...UInt32(0xFFFF)).compactMap(Unicode.Scalar.init).filter {
            MobileApplicationPolicy.serviceWhitespace.contains($0)
        }
        for scalar in serviceSpaces {
            let hiddenName = String(scalar) + ".pdf"
            var hiddenRejected = false
            do { try profile.selectResume(pdf, filename: hiddenName) } catch { hiddenRejected = true }
            let recorded = ApplicationCVDetails(attempt: ["resumeName": .string(hiddenName), "profileRevision": .number(7)])
            let keptOnTheRow = hiddenName == hiddenName.trimmingCharacters(in: .whitespacesAndNewlines)
            check(hiddenRejected && profile == previousPDF
                && MobileApplicationPolicy.resumeError(pdf, filename: hiddenName) == "Use a short PDF filename without path characters."
                && MobileApplicationPolicy.receiptResumeName(hiddenName) == nil
                && recorded.resumeName == (keptOnTheRow ? hiddenName : nil)
                && recorded.profileRevision == 7,
                "A stored receipt keeps a service-hidden PDF name on the row, and the CV line withholds it")
        }
        let hiddenFile = directory.appendingPathComponent(" .pdf")
        try pdf.write(to: hiddenFile)
        var hiddenRead: Error?
        do { _ = try MobileApplicationPolicy.readResume(at: hiddenFile) } catch { hiddenRead = error }
        check((hiddenRead as? MobileApplicationError)?.message == "Use a short PDF filename without path characters."
            && hiddenFile.lastPathComponent == " .pdf" && profile == previousPDF,
            "A file named with one ordinary space and .pdf is refused before it replaces the saved CV")
        let spacedArabic = " سيرة.pdf"
        let spacedMark = " \u{200F}سيرة.pdf"
        let keptNames = [
            spacedArabic: "سيرة.pdf",
            spacedMark: "\u{200F}سيرة.pdf",
            "\u{200E}.pdf": "\u{200E}.pdf",
            "\u{061C}سيرة.pdf": "\u{061C}سيرة.pdf"
        ]
        for (original, serviceName) in keptNames {
            var selected = previousPDF
            try selected.selectResume(pdf, filename: original)
            let acknowledgedName = original.trimmingCharacters(in: MobileApplicationPolicy.serviceWhitespace)
            var acknowledged = selected
            acknowledged.resumeName = acknowledgedName
            acknowledged.resumeData = nil
            acknowledged.resumeChanged = false
            let displayed = MobileApplicationPolicy.receiptResumeName(original)
            check(MobileApplicationPolicy.resumeError(pdf, filename: original) == nil
                && selected.resumeName == original
                && selected.payload()["resume"]?.object["name"]?.string == original
                && selected.resumeName.unicodeScalars.elementsEqual(original.unicodeScalars)
                && selected.resumeData == pdf
                && acknowledgedName == serviceName
                && selected.confirmsResumeChange(in: acknowledged)
                && displayed == (original == original.trimmingCharacters(in: .whitespacesAndNewlines) ? original : nil)
                && profile == previousPDF,
                "An accepted filename keeps its original characters, and the CV line withholds only ordinary leading or trailing space")
        }
        var historicalDraft = PhoneApplicationProfile()
        historicalDraft.resumeName = " .pdf"
        historicalDraft.resumeData = pdf
        let reloadedHidden = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(historicalDraft))
        historicalDraft.resumeName = spacedMark
        let reloadedSpaced = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(historicalDraft))
        check(reloadedHidden.resumeName == " .pdf" && reloadedHidden.resumeData == pdf
            && reloadedSpaced.resumeName.unicodeScalars.elementsEqual(spacedMark.unicodeScalars)
            && reloadedSpaced.resumeData == pdf,
            "Stored drafts keep a leading-space hidden name and an Arabic name with its direction mark")
        let replacementBytes = Data(String(decoding: pdf, as: UTF8.self)
            .replacingOccurrences(of: "/MediaBox [0 0 612 792]", with: "/MediaBox [0 0 600 800]").utf8)
        var replacedPDF = profile
        try replacedPDF.selectResume(replacementBytes, filename: "New.pdf")
        check(replacedPDF.resumeName == "New.pdf" && replacedPDF.resumeData == replacementBytes
            && replacedPDF.resumeSize == replacementBytes.count && replacedPDF.resumeSHA256 != previousPDF.resumeSHA256
            && profile == previousPDF, "A distinct valid PDF replaces only the selected draft with its exact new identity")
        try Data(repeating: 1, count: MobileApplicationPolicy.maximumResumeBytes + 1).write(to: file)
        var oversizedRejected = false
        do { _ = try MobileApplicationPolicy.readResume(at: file) } catch { oversizedRejected = true }
        check(oversizedRejected && profile == previousPDF, "An unreadable replacement keeps the full previous PDF identity")
        check(MobileApplicationPolicy.isFileSelectionCancelled(CocoaError(.userCancelled)), "File-picker cancellation is distinct from an invalid PDF")
        let missing = directory.appendingPathComponent("Evicted-from-iCloud.pdf")
        var missingFailure: Error?
        do { _ = try MobileApplicationPolicy.readResume(at: missing) } catch { missingFailure = error }
        guard let missingFailure else { preconditionFailure("A missing Files item must fail before it can replace a saved CV") }
        check((missingFailure as? MobileApplicationError)?.message == MobileApplicationPolicy.unavailableResumeMessage
            && missingFailure.localizedDescription == MobileApplicationPolicy.unavailableResumeMessage
            && !MobileApplicationPolicy.isFileSelectionCancelled(missingFailure)
            && CocoaError(.userCancelled).localizedDescription != MobileApplicationPolicy.unavailableResumeMessage
            && profile == previousPDF,
            "An unmaterialized Files item reports an actionable open failure, distinct from cancellation, and keeps the saved CV")
        let denied = directory.appendingPathComponent("Security-scoped-denied.pdf")
        try pdf.write(to: denied)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: denied.path)
        var deniedFailure: Error?
        do { _ = try MobileApplicationPolicy.readResume(at: denied) } catch { deniedFailure = error }
        if geteuid() == 0 {
            let denialIsActionable = deniedFailure.map {
                ($0 as? MobileApplicationError)?.message == MobileApplicationPolicy.unavailableResumeMessage
                    && !MobileApplicationPolicy.isFileSelectionCancelled($0)
            } ?? false
            check((deniedFailure == nil || denialIsActionable) && profile == previousPDF,
                  "Mode 000 is an OS boundary for root; any denial stays actionable and the saved CV is untouched")
        } else {
            guard let deniedFailure else { preconditionFailure("A mode 000 file must fail for a non-root reader") }
            check((deniedFailure as? MobileApplicationError)?.message == MobileApplicationPolicy.unavailableResumeMessage
                && !MobileApplicationPolicy.isFileSelectionCancelled(deniedFailure) && profile == previousPDF,
                "A denied file read uses the same actionable failure and keeps the saved CV")
        }
        let retryURL = directory.appendingPathComponent("Retry-B.pdf")
        try replacementBytes.write(to: retryURL)
        let retried = try MobileApplicationPolicy.readResume(at: retryURL)
        check(retried == replacementBytes && retried != previousPDF.resumeData,
              "The retry opens the distinct PDF that is now available")
        try profile.selectResume(retried, filename: retryURL.lastPathComponent)
        check(profile.resumeName == "Retry-B.pdf" && profile.resumeData == retried
            && profile.resumeSize == retried.count && profile.resumeSHA256 != previousPDF.resumeSHA256,
            "A successful retry replaces the saved CV only after the file opens")
        let maximumBytes = MobileApplicationPolicy.maximumResumeBytes
        // Hosted résumé validation allows dataBase64.length <= ceil(maxBytes / 3) * 4,
        // which is larger than the decoded file. Integer (n + 2) / 3 is that ceiling.
        let serviceBase64Ceiling = ((maximumBytes + 2) / 3) * 4
        let exactFile = Self.syntheticPDF(byteCount: maximumBytes)
        let exactURL = directory.appendingPathComponent("Exact-maximum.pdf")
        try exactFile.write(to: exactURL)
        let readExact = try MobileApplicationPolicy.readResume(at: exactURL)
        let encodedExact = readExact.base64EncodedString()
        check(readExact.count == maximumBytes && readExact == exactFile
            && MobileApplicationPolicy.resumeError(readExact, filename: "Exact-maximum.pdf") == nil
            && encodedExact.utf8.count > maximumBytes
            && encodedExact.utf8.count == serviceBase64Ceiling
            && Data(base64Encoded: encodedExact) == readExact,
            "The exact 5 MiB PDF is accepted, and its longer base64 form meets the service ceiling")
        var bounded = PhoneApplicationProfile()
        try bounded.selectResume(pdf, filename: "Smaller.pdf")
        let smallerCV = bounded
        var oversizedRejectedBySelection = false
        do { try bounded.selectResume(exactFile + Data([0x0A]), filename: "One-byte-over.pdf") }
        catch { oversizedRejectedBySelection = true }
        check(oversizedRejectedBySelection
            && (exactFile + Data([0x0A])).count == maximumBytes + 1
            && MobileApplicationPolicy.resumeError(exactFile + Data([0x0A]), filename: "One-byte-over.pdf") == "Choose a PDF no larger than 5 MB."
            && bounded == smallerCV,
            "One byte over the maximum leaves the previously saved smaller CV usable")
        try bounded.selectResume(readExact, filename: "Exact-maximum.pdf")
        let uploaded = bounded.payload()["resume"]?.object
        let uploadedEncoded = uploaded?["dataBase64"]?.string
        let uploadedBody = try JSONEncoder().encode(bounded.payload())
        check(bounded.resumeData == readExact && bounded.resumeSize == maximumBytes
            && uploaded?["name"]?.string == "Exact-maximum.pdf"
            && uploaded?["mime"]?.string == "application/pdf"
            && uploadedEncoded == encodedExact
            && uploadedBody.count > maximumBytes,
            "The upload body carries the exact file as base64 and is not rejected for being longer than 5 MiB")
        let arabic = "سيرة ذاتية"
        let fillerCount = 180 - (arabic.utf16.count + "-CV-".utf16.count + ".pdf".utf16.count)
        let bilingual = arabic + "-CV-" + String(repeating: "ب", count: fillerCount) + ".pdf"
        let overlongName = arabic + "-CV-" + String(repeating: "ب", count: fillerCount + 1) + ".pdf"
        check(bilingual.utf16.count == 180 && bilingual.count == 180 && bilingual.hasSuffix(".pdf")
            && overlongName.utf16.count == 181,
            "The bilingual fixture uses the service's 180 UTF-16-unit filename boundary")
        var named = PhoneApplicationProfile()
        try named.selectResume(pdf, filename: "Smaller.pdf")
        let beforeLongName = named
        var overlongRejected = false
        do { try named.selectResume(pdf, filename: overlongName) } catch { overlongRejected = true }
        check(overlongRejected && named == beforeLongName, "A 181-unit bilingual filename keeps the previous CV")
        try named.selectResume(pdf, filename: bilingual)
        check(named.resumeName == bilingual && named.resumeData == pdf
            && named.payload()["resume"]?.object["name"]?.string == bilingual,
            "A 180-unit bilingual filename is uploaded unchanged")
        let document = "\u{1F4C4}"
        let serviceName = String(repeating: "a", count: 144) + String(repeating: document, count: 16) + ".pdf"
        let serviceRejectedName = String(repeating: "a", count: 145) + String(repeating: document, count: 16) + ".pdf"
        check(serviceName.utf16.count == 180 && serviceName.count == 164 && serviceName.utf8.count == 212
            && serviceRejectedName.utf16.count == 181 && serviceRejectedName.count == 165
            && serviceRejectedName.utf8.count == 213,
            "The non-BMP filename is 144 or 145 ASCII letters, sixteen document emoji, and .pdf")
        let acceptedURL = directory.appendingPathComponent(serviceName)
        try pdf.write(to: acceptedURL)
        let acceptedBytes = try MobileApplicationPolicy.readResume(at: acceptedURL)
        let beforeNonBMP = named
        var nonBMPRejected = false
        var nonBMPRead: Error?
        do { try named.selectResume(pdf, filename: serviceRejectedName) } catch { nonBMPRejected = true }
        let rejectedURL = directory.appendingPathComponent(serviceRejectedName)
        try pdf.write(to: rejectedURL)
        do { _ = try MobileApplicationPolicy.readResume(at: rejectedURL) } catch { nonBMPRead = error }
        check(nonBMPRejected && named == beforeNonBMP
            && MobileApplicationPolicy.resumeError(pdf, filename: serviceRejectedName) == "Use a short PDF filename without path characters."
            && (nonBMPRead as? MobileApplicationError)?.message == "Use a short PDF filename without path characters.",
            "181 UTF-16 units are rejected at selection with the existing filename message and the previous CV stays")
        try named.selectResume(acceptedBytes, filename: acceptedURL.lastPathComponent)
        check(acceptedBytes == pdf && named.resumeName == serviceName && named.resumeData == pdf
            && named.payload()["resume"]?.object["name"]?.string == serviceName,
            "180 UTF-16 units open through readResume and selectResume and the filename is stored unchanged")
        let directional = "CV-\u{202E}سيرة.pdf"
        try named.selectResume(pdf, filename: directional)
        check(named.resumeName == directional && named.resumeData == pdf
            && named.payload()["resume"]?.object["name"]?.string == directional
            && directional.unicodeScalars.contains { $0.value == 0x202E }
            && named.resumeName.unicodeScalars.elementsEqual(directional.unicodeScalars),
            "A valid PDF keeps U+202E in the uploaded filename with no rewriting")
        var expired: MobileApplicationError?
        do { _ = try MobileApplicationResponse.decode(Data("gateway error".utf8), statusCode: 401) }
        catch let error as MobileApplicationError { expired = error }
        check(expired?.statusCode == 401, "Malformed 401 body still carries session-expiry status")
        let conflictBody = try JSONEncoder().encode(["ok": ApplicationValue.bool(false), "error": .object(["code": .string("stale_profile")])])
        var conflict: MobileApplicationError?
        do { _ = try MobileApplicationResponse.decode(conflictBody, statusCode: 409) }
        catch let error as MobileApplicationError { conflict = error }
        check(conflict?.statusCode == 409 && conflict?.code == "stale_profile", "Conflict status and code survive response decoding")
        let deletingBody = try JSONEncoder().encode(["ok": ApplicationValue.bool(false), "error": .object(["code": .string("account_deleting")])])
        var deleting: MobileApplicationError?
        do { _ = try MobileApplicationResponse.decode(deletingBody, statusCode: 409) }
        catch let error as MobileApplicationError { deleting = error }
        check(deleting?.code == "account_deleting" && deleting?.message.contains("being deleted") == true,
              "Pending account deletion has an actionable explanation instead of a profile-conflict prompt")
        var legacyCV = PhoneApplicationProfile()
        try legacyCV.selectResume(SyntheticPDF.onePage, filename: "Fictional.pdf")
        check(legacyCV.needsCVAutofill, "An older saved local PDF without a reader marker needs one rescue read")
        legacyCV.completeCVAutofill(for: "wrong-digest")
        check(legacyCV.needsCVAutofill, "A read for another PDF cannot complete this PDF")
        legacyCV.completeCVAutofill(for: legacyCV.resumeSHA256!)
        check(!legacyCV.needsCVAutofill && legacyCV.payload()["cvAutofillMarker"] == nil,
              "Completion is tied to the exact PDF and excluded from the service payload")
        var persistedCV = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(legacyCV))
        persistedCV.firstName = "" // An intentional clear after the read must not schedule another one.
        check(!persistedCV.needsCVAutofill, "A cleared field does not defeat the persisted completion marker")
        try persistedCV.selectResume(SyntheticPDF.onePage, filename: "Same-bytes.pdf")
        check(!persistedCV.needsCVAutofill, "Selecting the same PDF bytes preserves completion")
        var metadataOnlyCV = PhoneApplicationProfile()
        metadataOnlyCV.adoptResumeMetadata(from: persistedCV)
        metadataOnlyCV.retainCVSections(from: persistedCV)
        check(metadataOnlyCV.resumeData == nil && !metadataOnlyCV.needsCVAutofill
              && metadataOnlyCV.cvAutofillMarker == persistedCV.cvAutofillMarker,
              "A same-digest service refresh retains local completion but never reads metadata-only CV")
        var replacementCV = persistedCV
        try replacementCV.selectResume(syntheticPDF(byteCount: 1_024), filename: "Different.pdf")
        check(replacementCV.needsCVAutofill && replacementCV.cvAutofillMarker == nil,
              "A different PDF gets a fresh read even when the filename is similar")
        replacementCV.removeResume()
        check(!replacementCV.needsCVAutofill && replacementCV.cvAutofillMarker == nil,
              "Removing the PDF also removes its local read marker")
        print("PASS \(checks) native application boundary checks")
    }

    /// A one-page PDF whose file length is exact. The content stream is spaces, which PDF
    /// treats as whitespace, so selection can judge the size boundary rather than page structure.
    private static func syntheticPDF(byteCount: Int) -> Data {
        let header = Data("%PDF-1.4\n".utf8)
        let objects = [
            "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
            "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n",
            "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R >>\nendobj\n"
        ].map { Data($0.utf8) }
        var streamLength = byteCount
        for _ in 0..<6 {
            var body = header
            var offsets = [0]
            for object in objects {
                offsets.append(body.count)
                body.append(object)
            }
            offsets.append(body.count)
            body.append(Data("4 0 obj\n<< /Length \(String(format: "%07d", streamLength)) >>\nstream\n".utf8))
            body.append(Data(repeating: 0x20, count: streamLength))
            body.append(Data("\nendstream\nendobj\n".utf8))
            let xrefAt = body.count
            var xref = Data("xref\n0 5\n0000000000 65535 f \n".utf8)
            for offset in offsets.dropFirst() {
                xref.append(Data(String(format: "%010d 00000 n \n", offset).utf8))
            }
            body.append(xref)
            body.append(Data("trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n\(xrefAt)\n%%EOF\n".utf8))
            let overhead = body.count - streamLength
            let next = byteCount - overhead
            if next == streamLength && body.count == byteCount { return body }
            streamLength = next
        }
        preconditionFailure("The synthetic PDF did not reach \(byteCount) bytes")
    }
}
