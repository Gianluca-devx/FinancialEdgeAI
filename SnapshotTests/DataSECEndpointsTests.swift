//
//  DataSECEndpointsTests.swift
//  SnapshotTests
//
//  SECEndpoints (spec "What we know"): the exact URLs of the company list, the submissions, the company facts and a
//  filing's primary document. Made-up CIKs and accessions.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Data: SECEndpoints")
struct DataSECEndpointsTests {

    @Test("The company list, submissions and company facts URLs, with the CIK zero-padded to 10 digits")
    func apiURLs() {
        #expect(SECEndpoints.tickers.absoluteString == "https://www.sec.gov/files/company_tickers_exchange.json")
        #expect(SECEndpoints.submissions(cik: 9900101).absoluteString
                == "https://data.sec.gov/submissions/CIK0009900101.json")
        #expect(SECEndpoints.companyFacts(cik: 9900101).absoluteString
                == "https://data.sec.gov/api/xbrl/companyfacts/CIK0009900101.json")
        #expect(SECEndpoints.submissions(cik: 7).absoluteString == "https://data.sec.gov/submissions/CIK0000000007.json")
    }

    @Test("The document URL: the CIK unpadded, the accession without dashes, then the primary document")
    func documentURL() {
        let url = SECEndpoints.document(cik: 9900101, accession: "0009900101-26-000004",
                                        primaryDocument: "nvli-20251231.htm")
        #expect(url.absoluteString
                == "https://www.sec.gov/Archives/edgar/data/9900101/000990010126000004/nvli-20251231.htm")
    }

    @Test("A primary document in a subfolder keeps its slash; a space is percent-encoded")
    func documentEncoding() {
        #expect(SECEndpoints.document(cik: 9900101, accession: "0009900101-26-000009",
                                      primaryDocument: "xslF345X05/form4.xml").absoluteString
                == "https://www.sec.gov/Archives/edgar/data/9900101/000990010126000009/xslF345X05/form4.xml")
        #expect(SECEndpoints.document(cik: 9900101, accession: "0009900101-26-000009",
                                      primaryDocument: "nvli 10k.htm").absoluteString
                == "https://www.sec.gov/Archives/edgar/data/9900101/000990010126000009/nvli%2010k.htm")
    }
}
