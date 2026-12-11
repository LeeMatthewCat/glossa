import Foundation
import XCTest
@testable import ReadingCore

final class FxTwitterImportTests: XCTestCase {

    // MARK: - URL Routing

    func testMatchesXAndTwitterStatusVariantsAndRejectsNonXURLs() throws {
        let variants = [
            "https://x.com/paulg/status/189000111222333444?s=20&t=abc",
            "https://www.x.com/paulg/status/189000111222333444",
            "https://mobile.x.com/paulg/status/189000111222333444/photo/1",
            "https://twitter.com/paulg/status/189000111222333444",
            "https://mobile.twitter.com/paulg/statuses/189000111222333444"
        ]
        for raw in variants {
            let url = try XCTUnwrap(URL(string: raw))
            guard case .status(let handle, let id, let canonical, let api)? = FxTwitterParser.match(url: url) else {
                return XCTFail("Expected .status route for \(raw)")
            }
            XCTAssertEqual(handle, "paulg")
            XCTAssertEqual(id, "189000111222333444")
            XCTAssertEqual(canonical.absoluteString, "https://x.com/paulg/status/189000111222333444")
            XCTAssertEqual(api.absoluteString, "https://api.fxtwitter.com/paulg/status/189000111222333444")
        }

        // `/i/web/status/:id`
        let webStatus = try XCTUnwrap(URL(string: "https://x.com/i/web/status/999888777"))
        if case .status(let handle, let id, _, let api)? = FxTwitterParser.match(url: webStatus) {
            XCTAssertEqual(handle, "i")
            XCTAssertEqual(id, "999888777")
            XCTAssertEqual(api.absoluteString, "https://api.fxtwitter.com/i/status/999888777")
        } else {
            XCTFail("Expected /i/web/status to route to FxTwitter API")
        }

        // Bare `/i/article/...`
        let bareArticle = try XCTUnwrap(URL(string: "https://x.com/i/article/190011223344"))
        if case .unsupportedArticleLink? = FxTwitterParser.match(url: bareArticle) {
            // Expected
        } else {
            XCTFail("Expected .unsupportedArticleLink for /i/article/...")
        }

        // Non-status X URL
        let profileURL = try XCTUnwrap(URL(string: "https://x.com/paulg"))
        if case .unsupportedXURL? = FxTwitterParser.match(url: profileURL) {
            // Expected
        } else {
            XCTFail("Expected .unsupportedXURL for profile URL")
        }

        // Ordinary web URL must not match X routing
        let normalURL = try XCTUnwrap(URL(string: "https://example.com/paulg/status/123"))
        XCTAssertNil(FxTwitterParser.match(url: normalURL))
    }

    // MARK: - Standard Public Tweet + Quote + Photos + Image Caching

    func testStandardPublicTweetPreviewAndImportCachesPhotosAndPreservesQuote() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("fx-tweet-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let tweetURL = "https://x.com/karpathy/status/1888000111222"
        let apiURL = "https://api.fxtwitter.com/karpathy/status/1888000111222"
        let photoURL = "https://pbs.twimg.com/media/sample_photo.png"

        let tweetJSON = """
        {
          "code": 200,
          "message": "OK",
          "tweet": {
            "url": "https://x.com/karpathy/status/1888000111222",
            "id": "1888000111222",
            "text": "Reading carefully builds intuition. Check https://t.co/abc123",
            "raw_text": {
              "text": "Reading carefully builds intuition. Check https://t.co/abc123 https://t.co/img999",
              "facets": [
                {
                  "type": "url",
                  "indices": [42, 61],
                  "original": "https://t.co/abc123",
                  "replacement": "https://docs.example.org/guide",
                  "display": "docs.example.org/guide"
                },
                {
                  "type": "media",
                  "indices": [62, 81],
                  "original": "https://t.co/img999"
                }
              ]
            },
            "author": {
              "name": "Andrej Karpathy",
              "screen_name": "karpathy"
            },
            "media": {
              "photos": [
                {
                  "type": "photo",
                  "url": "\(photoURL)",
                  "altText": "Architecture diagram"
                }
              ],
              "all": [
                {
                  "type": "photo",
                  "url": "\(photoURL)",
                  "altText": "Architecture diagram"
                }
              ]
            },
            "quote": {
              "text": "Small focused habits compound over years.",
              "author": {
                "name": "Paul Graham",
                "screen_name": "paulg"
              }
            }
          }
        }
        """

        let fetcher = MockWebFetcher()
        fetcher.responses[apiURL] = .success(
            WebFetchResponse(
                data: Data(tweetJSON.utf8),
                finalURL: URL(string: apiURL)!,
                mimeType: "application/json"
            )
        )
        fetcher.responses[photoURL] = .success(
            WebFetchResponse(
                data: WebImportTests.samplePNG,
                finalURL: URL(string: photoURL)!,
                mimeType: "image/png"
            )
        )

        let cache = ArticleImageCache(rootDirectory: tempRoot)
        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            webFetcher: fetcher,
            imageCache: cache
        )

        // 1. Preview calls FxTwitter API only, without downloading photos yet
        let preview = try await service.previewWebArticle(urlString: tweetURL)
        XCTAssertEqual(fetcher.requestedURLs.map(\.absoluteString), [apiURL])
        XCTAssertEqual(preview.sourceURL, tweetURL)
        XCTAssertTrue(preview.title.contains("Andrej Karpathy (@karpathy)"))
        XCTAssertEqual(preview.imageCount, 1) // deduplicated between media.photos and media.all
        XCTAssertEqual(preview.imageURLs, [photoURL])
        XCTAssertEqual(preview.sentenceCount, 3) // 2 tweet sentences + 1 quoted sentence

        // Verify link expansion & quote blockquote
        XCTAssertTrue(preview.rawBody.contains("[docs.example.org/guide](https://docs.example.org/guide)"))
        XCTAssertFalse(preview.rawBody.contains("https://t.co/img999"))
        XCTAssertTrue(preview.blocks.contains { block in
            if case .blockquote(let sentences) = block {
                return sentences.contains { $0.contains("Paul Graham (@paulg)") && $0.contains("Small focused habits") }
            }
            return false
        })

        // 2. Confirm import downloads photo into cache and stores article
        let imported = try await service.importWebArticle(preview: preview, titleOverride: "Custom X Post Title")
        XCTAssertEqual(imported.title, "Custom X Post Title")
        XCTAssertEqual(imported.sourceURL, tweetURL)
        XCTAssertEqual(fetcher.requestedURLs.map(\.absoluteString), [apiURL, photoURL])

        let storedImage = imported.blocks.first { if case .image = $0 { return true }; return false }
        guard case .image(let src, let fileName?, let caption)? = storedImage else {
            return XCTFail("Expected cached photo block")
        }
        XCTAssertEqual(src, photoURL)
        XCTAssertEqual(caption, "Architecture diagram")
        let cachedFile = try XCTUnwrap(service.cachedImageURL(articleId: imported.id, fileName: fileName))
        XCTAssertEqual(try Data(contentsOf: cachedFile), WebImportTests.samplePNG)
    }

    // MARK: - Blue-Check X Article (DraftJS Full Structure)

    func testXArticleDraftJSParsesHeadingsStylesListsCodeCoverAndEmbeddedMedia() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("fx-article-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let postURL = "https://x.com/writer/status/1999000111222"
        let apiURL = "https://api.fxtwitter.com/writer/status/1999000111222"
        let coverURL = "https://pbs.twimg.com/media/article_cover.png"
        let inlineImgURL = "https://pbs.twimg.com/media/article_inline.png"

        let articleJSON = """
        {
          "code": 200,
          "message": "OK",
          "tweet": {
            "url": "\(postURL)",
            "id": "1999000111222",
            "text": "https://t.co/articlelink",
            "author": {
              "name": "Ada Lovelace",
              "screen_name": "writer"
            },
            "article": {
              "title": "Why Deep Reading Matters",
              "preview_text": "Fallback preview text.",
              "cover_media": {
                "media_info": {
                  "original_img_url": "\(coverURL)"
                }
              },
              "media_entities": [
                {
                  "media_id": "m100",
                  "media_info": {
                    "original_img_url": "\(inlineImgURL)",
                    "alt_text": "Reading flow chart"
                  }
                }
              ],
              "content": {
                "blocks": [
                  {
                    "type": "header-two",
                    "text": "Focus Beats Speed",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "unstyled",
                    "text": "Use active recall, italic cues, old habits, code(), and visit docs.",
                    "inlineStyleRanges": [
                      { "offset": 4, "length": 13, "style": "BOLD" },
                      { "offset": 19, "length": 6, "style": "ITALIC" },
                      { "offset": 32, "length": 10, "style": "STRIKETHROUGH" },
                      { "offset": 44, "length": 6, "style": "CODE" }
                    ],
                    "entityRanges": [
                      { "offset": 62, "length": 4, "key": 0 }
                    ]
                  },
                  {
                    "type": "unordered-list-item",
                    "text": "Read one sentence at a time.",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "unordered-list-item",
                    "text": "Look up unfamiliar words immediately.",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "ordered-list-item",
                    "text": "First step.",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "ordered-list-item",
                    "text": "Second step.",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "blockquote",
                    "text": "Attention is the rarest form of generosity.",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "code-block",
                    "text": "let focus = true",
                    "data": { "language": "swift" },
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "code-block",
                    "text": "print(focus)",
                    "inlineStyleRanges": [],
                    "entityRanges": []
                  },
                  {
                    "type": "atomic",
                    "text": " ",
                    "inlineStyleRanges": [],
                    "entityRanges": [{ "offset": 0, "length": 1, "key": 1 }]
                  },
                  {
                    "type": "atomic",
                    "text": " ",
                    "inlineStyleRanges": [],
                    "entityRanges": [{ "offset": 0, "length": 1, "key": 2 }]
                  }
                ],
                "entityMap": [
                  {
                    "key": "0",
                    "value": {
                      "type": "LINK",
                      "data": { "url": "https://reading.example.com" }
                    }
                  },
                  {
                    "key": "1",
                    "value": {
                      "type": "MEDIA",
                      "data": {
                        "caption": "Study pipeline",
                        "mediaItems": [{ "mediaId": "m100" }]
                      }
                    }
                  },
                  {
                    "key": "2",
                    "value": {
                      "type": "DIVIDER",
                      "data": {}
                    }
                  }
                ]
              }
            }
          }
        }
        """

        let fetcher = MockWebFetcher()
        fetcher.responses[apiURL] = .success(
            WebFetchResponse(data: Data(articleJSON.utf8), finalURL: URL(string: apiURL)!, mimeType: "application/json")
        )
        fetcher.responses[coverURL] = .success(
            WebFetchResponse(data: WebImportTests.samplePNG, finalURL: URL(string: coverURL)!, mimeType: "image/png")
        )
        fetcher.responses[inlineImgURL] = .success(
            WebFetchResponse(data: WebImportTests.samplePNG, finalURL: URL(string: inlineImgURL)!, mimeType: "image/png")
        )

        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            webFetcher: fetcher,
            imageCache: ArticleImageCache(rootDirectory: tempRoot)
        )

        let preview = try await service.previewWebArticle(urlString: postURL)
        XCTAssertEqual(preview.title, "Why Deep Reading Matters")
        XCTAssertEqual(preview.sourceURL, postURL)
        XCTAssertEqual(preview.imageCount, 2)
        XCTAssertEqual(preview.imageURLs, [coverURL, inlineImgURL])

        XCTAssertTrue(preview.blocks.contains(.heading(level: 2, text: "Focus Beats Speed")))
        XCTAssertTrue(preview.blocks.contains(.list(
            ordered: false,
            items: [["Read one sentence at a time."], ["Look up unfamiliar words immediately."]]
        )))
        XCTAssertTrue(preview.blocks.contains(.list(
            ordered: true,
            items: [["First step."], ["Second step."]]
        )))
        XCTAssertTrue(preview.blocks.contains(.blockquote(sentences: ["Attention is the rarest form of generosity."])))
        XCTAssertTrue(preview.blocks.contains(.codeBlock(language: "swift", code: "let focus = true\nprint(focus)")))
        XCTAssertTrue(preview.blocks.contains(.image(source: inlineImgURL, fileName: nil, caption: "Study pipeline")))
        XCTAssertTrue(preview.blocks.contains(.thematicBreak))

        // Verify inline styles (bold, italic, strike, code, link) survived into InlineParser runs!
        guard let paraBlock = preview.blocks.first(where: { if case .paragraph = $0 { return true }; return false }),
              case .paragraph(let sentences) = paraBlock else {
            return XCTFail("Expected styled paragraph block")
        }
        let runs = InlineParser.parse(sentences[0])
        XCTAssertTrue(runs.contains { $0.text == "active recall" && $0.bold })
        XCTAssertTrue(runs.contains { $0.text == "italic" && $0.italic })
        XCTAssertTrue(runs.contains { $0.text == "old habits" && $0.strike })
        XCTAssertTrue(runs.contains { $0.text == "code()" && $0.kind == .code })
        XCTAssertTrue(runs.contains { $0.text == "docs" && $0.kind == .link("https://reading.example.com") })

        // Confirm import caches both cover and inline images
        let imported = try await service.importWebArticle(preview: preview)
        let cachedImages = imported.blocks.compactMap { block -> String? in
            if case .image(_, let fileName?, _) = block { return fileName }
            return nil
        }
        XCTAssertEqual(cachedImages.count, 2)
        for name in cachedImages {
            XCTAssertNotNil(service.cachedImageURL(articleId: imported.id, fileName: name))
        }
    }

    func testXArticleFallsBackToPreviewTextWhenDraftJSBlocksAreMissing() throws {
        let json = """
        {
          "code": 200,
          "message": "OK",
          "tweet": {
            "url": "https://x.com/author/status/123456",
            "author": { "name": "Author", "screen_name": "author" },
            "article": {
              "title": "Preview Only Article",
              "preview_text": "First fallback sentence. Second fallback sentence."
            }
          }
        }
        """
        let preview = try FxTwitterParser.parse(
            jsonData: Data(json.utf8),
            sourceURL: URL(string: "https://x.com/author/status/123456")!
        )
        XCTAssertEqual(preview.title, "Preview Only Article")
        XCTAssertEqual(preview.sentenceCount, 2)
    }

    // MARK: - Friendly Chinese Error Guidance

    func testFriendlyErrorsForBareArticleLinkPrivatePostAndAPIFailures() async throws {
        let fetcher = MockWebFetcher()
        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: nil, webFetcher: fetcher)

        // 1. Bare `/i/article/...` link -> fails immediately with zero network calls
        do {
            _ = try await service.previewWebArticle(urlString: "https://x.com/i/article/2026000111")
            XCTFail("Expected xArticleBareLinkUnsupported")
        } catch let err as WebImportError {
            XCTAssertEqual(err, .xArticleBareLinkUnsupported)
            XCTAssertTrue(err.localizedDescription.contains("貼文字"))
            XCTAssertTrue(err.localizedDescription.contains("/i/article"))
            XCTAssertTrue(fetcher.requestedURLs.isEmpty)
        }

        // 2. 404 / private / deleted tweet
        let missingAPI = "https://api.fxtwitter.com/privateuser/status/404000"
        fetcher.responses[missingAPI] = .failure(WebImportError.httpStatus(404))
        do {
            _ = try await service.previewWebArticle(urlString: "https://x.com/privateuser/status/404000")
            XCTFail("Expected xPostUnavailable")
        } catch let err as WebImportError {
            XCTAssertEqual(err, .xPostUnavailable(404))
            XCTAssertTrue(err.localizedDescription.contains("私人帳號"))
            XCTAssertTrue(err.localizedDescription.contains("貼文字"))
        }

        // 3. 403 / protected account
        let forbiddenAPI = "https://api.fxtwitter.com/locked/status/403000"
        fetcher.responses[forbiddenAPI] = .failure(WebImportError.httpStatus(403))
        do {
            _ = try await service.previewWebArticle(urlString: "https://x.com/locked/status/403000")
            XCTFail("Expected xPostUnavailable(403)")
        } catch let err as WebImportError {
            XCTAssertEqual(err, .xPostUnavailable(403))
            XCTAssertTrue(err.localizedDescription.contains("貼文字"))
        }

        // 4. 500 FxTwitter API outage
        let outageAPI = "https://api.fxtwitter.com/someone/status/500000"
        fetcher.responses[outageAPI] = .failure(WebImportError.httpStatus(500))
        do {
            _ = try await service.previewWebArticle(urlString: "https://x.com/someone/status/500000")
            XCTFail("Expected xServiceError")
        } catch let err as WebImportError {
            if case .xServiceError(let detail) = err {
                XCTAssertTrue(detail.contains("500"))
            } else {
                XCTFail("Unexpected error: \(err)")
            }
            XCTAssertTrue(err.localizedDescription.contains("FxTwitter"))
            XCTAssertTrue(err.localizedDescription.contains("貼文字"))
        }

        // 5. Malformed JSON response
        let badJSONAPI = "https://api.fxtwitter.com/someone/status/999000"
        fetcher.responses[badJSONAPI] = .success(
            WebFetchResponse(data: Data("<html>Not JSON</html>".utf8), finalURL: URL(string: badJSONAPI)!)
        )
        do {
            _ = try await service.previewWebArticle(urlString: "https://x.com/someone/status/999000")
            XCTFail("Expected xServiceError for malformed JSON")
        } catch let err as WebImportError {
            if case .xServiceError = err {
                XCTAssertTrue(err.localizedDescription.contains("貼文字"))
            } else {
                XCTFail("Unexpected error: \(err)")
            }
        }
    }
}
