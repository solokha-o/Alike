import Foundation
import Testing
import XCUIAutomation

extension UITests {
    /// The review of 1 group of 4 photos: 1 Best Shot and 3 photos that can be selected.
    /// `CleanupTests` moves all 3, and the group is then gone.
    @MainActor struct ClusterReviewTests {
        /// The two ways to change the Best Shot. The result must be the same.
        enum BestShotAction: CaseIterable {
            case contextMenu
            case swipe
        }

        /// With Premium, because a free user with 2 selected photos gets a card above the
        /// grid, and it moves the tiles.
        @Test func tapSelectsAPhotoAndASecondTapClearsIt() async throws {
            try await withOpenGroup(extraArguments: ["-AlikeFakePremium", "YES"]) { app in
                let photos = try otherPhotos(in: app)
                try #require(photos.count == 3)
                let first = tiles(in: app).element(boundBy: photos[0])
                let second = tiles(in: app).element(boundBy: photos[1])

                first.tap()
                try expectSelection([photos[0]], in: app)
                second.tap()
                try expectSelection([photos[0], photos[1]], in: app)
                first.tap()
                try expectSelection([photos[1]], in: app)
                second.tap()
                try expectSelection([], in: app)
            }
        }

        /// The same photo and the same checks as for the tap. A swipe opens the
        /// buttons and changes nothing until a tap on one of them.
        @Test func swipeSelectsAPhotoAndKeepsIt() async throws {
            try await withOpenGroup { app in
                let photo = try #require(otherPhotos(in: app).first)
                let tile = tiles(in: app).element(boundBy: photo)

                openSwipeButtons(of: tile, toward: .left)
                let select = try requireButton(symbol: "checkmark.circle", in: app)
                #expect(!tile.isSelected)
                select.tap()
                try expectSelection([photo], in: app)

                openSwipeButtons(of: tile, toward: .right)
                let keep = try requireButton(symbol: "arrow.uturn.backward.circle", in: app)
                #expect(tile.isSelected)
                keep.tap()
                try expectSelection([], in: app)
            }
        }

        @Test(arguments: BestShotAction.allCases)
        func makeBestShotMovesTheMark(action: BestShotAction) async throws {
            try await withOpenGroup { app in
                let oldBestShot = try bestShot(in: app)
                let newBestShot = try #require(otherPhotos(in: app).first)

                try makeBestShot(newBestShot, with: action, in: app)
                #expect(try bestShot(in: app) == newBestShot)

                // A tap does not select the Best Shot, and the old one is a usual photo now.
                tiles(in: app).element(boundBy: newBestShot).tap()
                try expectSelection([], in: app)
                tiles(in: app).element(boundBy: oldBestShot).tap()
                try expectSelection([oldBestShot], in: app)
            }
        }

        @Test func cancelledMoveChangesNothing() async throws {
            try await withOpenGroup { app in
                let photo = try #require(otherPhotos(in: app).first)
                tiles(in: app).element(boundBy: photo).tap()
                try expectSelection([photo], in: app)

                try app.tapElement(AccessibilityID.Details.moveButton)
                try app.tapElement(AccessibilityID.Details.cancelMoveButton)
                #expect(app.alerts.firstMatch.waitForNonExistence(timeout: 10))
                #expect(tiles(in: app).count == 4)
                try expectSelection([photo], in: app)
            }
        }

        /// Nothing tells the photos apart in the tree, so this checks how many are left. It
        /// reads the number on the card, which is faster than to open the group again.
        ///
        /// Only a fake library may run this: its photos stay in the photo library.
        @Test func moveRemovesOnePhoto() async throws {
            try await withOpenGroup { app in
                let photo = try #require(otherPhotos(in: app).first)
                tiles(in: app).element(boundBy: photo).tap()
                try expectSelection([photo], in: app)

                try app.tapElement(AccessibilityID.Details.moveButton)
                try app.tapElement(AccessibilityID.Details.confirmMoveButton)
                #expect(app.element(AccessibilityID.Details.photoTile).waitForNonExistence(timeout: 10))
                try requireUpdatedCard(photoCount: 3, in: app)
            }
        }

        /// The stores of a fake library are in memory, so this checks one launch only.
        @Test func reopenedGroupKeepsTheReview() async throws {
            try await withOpenGroup { app in
                let photos = try otherPhotos(in: app)
                try #require(photos.count == 3)
                try makeBestShot(photos[0], with: .swipe, in: app)
                tiles(in: app).element(boundBy: photos[1]).tap()
                try expectReview(bestShot: photos[0], selected: photos[1], in: app)

                // iPhone Duo has this button at the side, not in the navigation bar.
                let backButton = app.buttons["BackButton"].firstMatch
                try #require(backButton.exists)
                backButton.tap()
                let tile = app.element(AccessibilityID.Details.photoTile)
                try #require(!tile.exists || tile.waitForNonExistence(timeout: 10), "The group did not close")
                try openGroup(in: app)

                try expectReview(bestShot: photos[0], selected: photos[1], in: app)
            }
        }

        @Test func pagerOpensPagesAndCloses() async throws {
            try await withOpenGroup { app in
                let photo = try #require(otherPhotos(in: app).first)
                tiles(in: app).element(boundBy: photo).press(forDuration: 1)
                try requireButton(symbol: "arrow.up.forward.square", in: app).tap()

                try app.requireElement(AccessibilityID.Details.pagerCloseButton)
                let indicator = app.pageIndicators.firstMatch
                #expect(indicator.wait(for: \.pageNumber, toEqual: photo + 1, timeout: 5))
                app.swipeLeft()
                #expect(indicator.wait(for: \.pageNumber, toEqual: photo + 2, timeout: 5))

                try app.tapElement(AccessibilityID.Details.pagerCloseButton)
                #expect(app.element(AccessibilityID.Details.pagerCloseButton).waitForNonExistence(timeout: 10))
                #expect(tiles(in: app).count == 4)
                try expectSelection([], in: app)
            }
        }

        /// From right to left, the drag that opens Select goes to the right. In
        /// English, that drag opens Make Best Shot.
        @Test func arabicWithLargeTextMirrorsTheSwipeAndFitsTheMoveButton() async throws {
            try await withOpenGroup(usesXXXLargeText: true, isRightToLeft: true) { app in
                // The badge text does scale: it is about 14 pt high at the default size, and 25 pt here.
                let badge = try tiles(in: app).element(boundBy: bestShot(in: app)).staticTexts.firstMatch
                try #require(badge.frame.height > 20, "The large text is not active")

                let photo = try #require(otherPhotos(in: app).first)
                openSwipeButtons(of: tiles(in: app).element(boundBy: photo), toward: .right)
                try requireButton(symbol: "checkmark.circle", in: app).tap()
                try expectSelection([photo], in: app)

                // The title keeps its full width, so a title that is too long leaves the button.
                let button = app.buttons[AccessibilityID.Details.moveButton]
                let title = button.staticTexts.firstMatch
                try #require(title.exists)
                #expect(button.frame.contains(title.frame), "The title \(title.frame) leaves \(button.frame)")
                #expect(app.frame.contains(button.frame), "The button \(button.frame) leaves the screen")
            }
        }

        /// The audit of the group with 1 selected photo. A new type of finding in an area fails
        /// the test. A known finding that is fixed also fails it: then remove it from the list.
        ///
        /// The audit does not report the intermittent ones in each run, so a fix of those does not
        /// fail the test.
        @Test(arguments: [false, true])
        func accessibilityAuditFindsNothingNew(isDark: Bool) async throws {
            try await withOpenGroup(isDark: isDark) { app in
                let photo = try #require(otherPhotos(in: app).first)
                tiles(in: app).element(boundBy: photo).tap()
                try expectSelection([photo], in: app)
                let photoFrame = tiles(in: app).firstMatch.frame
                try #require(app.backgroundIsDark(besidePhoto: photoFrame) == isDark, "The appearance is wrong")

                // The Best Shot badge must fit in the tile, so its text stops growing at xxxLarge.
                let known = [
                    AuditFinding(.dynamicType, in: .badge),
                ]
                // In light mode, iPhone 17 reports the badge, but its text is black on a light background.
                let intermittent = isDark ? [] : [AuditFinding(.contrast, in: .badge)]
                let findings = try auditFindings(in: app)
                for finding in known + intermittent {
                    withKnownIssue("\(finding)", isIntermittent: intermittent.contains(finding)) {
                        #expect(!findings.contains(finding))
                    }
                }
                #expect(findings.subtracting(known + intermittent).isEmpty)
            }
        }

        // MARK: - Audit

        /// The texts that the audit reports have no identifier, so their place names them.
        private struct AuditFinding: Hashable, CustomStringConvertible {
            /// `badge` is the text of the Best Shot badge, and `unknown` is a finding without an element.
            enum Area { case summary, photoTile, badge, moveButton, other, unknown }

            private let type: UInt64
            private let area: Area

            init(_ type: XCUIAccessibilityAuditType, in area: Area) {
                self.type = UInt64(type.rawValue)
                self.area = area
            }

            /// The numbers of the types are in `XCUIAccessibilityAuditType`.
            var description: String {
                "audit type \(type) in \(area)"
            }
        }

        private func auditFindings(in app: XCUIApplication) throws -> Set<AuditFinding> {
            let moveButton = app.element(AccessibilityID.Details.moveButton).frame
            let photos = tiles(in: app).allElementsBoundByIndex.map(\.frame)
            let gridTop = photos.map(\.minY).min() ?? 0
            let barBottom = app.navigationBars.firstMatch.frame.maxY

            func area(of element: XCUIElement?) -> AuditFinding.Area {
                guard let element, element.exists else { return .unknown }
                let frame = element.frame
                if moveButton.contains(frame) { return .moveButton }
                if photos.contains(where: { $0.contains(frame) }) {
                    return element.elementType == .staticText ? .badge : .photoTile
                }
                return frame.minY >= barBottom && frame.maxY <= gridTop ? .summary : .other
            }

            var findings: Set<AuditFinding> = []
            try app.performAccessibilityAudit { issue in
                let finding = AuditFinding(issue.auditType, in: area(of: issue.element))
                findings.insert(finding)
                print("\(finding): \(issue.compactDescription), \(issue.element?.label ?? "no element")")
                return true
            }
            return findings
        }

        // MARK: - Helpers

        private func withOpenGroup(
            usesXXXLargeText: Bool = false,
            isRightToLeft: Bool = false,
            isDark: Bool = false,
            extraArguments: [String] = [],
            _ body: @MainActor (XCUIApplication) async throws -> Void
        ) async throws {
            let launch = AppLaunch(
                fakeLibrary: "oneCluster",
                usesXXXLargeText: usesXXXLargeText,
                isRightToLeft: isRightToLeft,
                isDark: isDark,
                extraArguments: extraArguments
            )
            try await withLaunchedApp(launch) { app in
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.openCleanupButton)
                try openGroup(in: app)
                try #require(tiles(in: app).count == 4)
                try await body(app)
            }
        }

        private func openGroup(in app: XCUIApplication) throws {
            try app.tapElement(AccessibilityID.Cleanup.clusterCard)
            try app.requireElement(AccessibilityID.Details.photoTile)
        }

        /// Waits for the card of the group after a move. The fake library keeps the ID of the
        /// group, and Cleanup does not update its cards when only the photos of a group change.
        /// It does when the tab opens.
        private func requireUpdatedCard(photoCount: Int, in app: XCUIApplication) throws {
            // The group screen first shows the progress, and then closes itself.
            try app.requireElement(AccessibilityID.Cleanup.clusterCard)
            // The only number in the card label is the photo count.
            let card = app.buttons.matching(identifier: AccessibilityID.Cleanup.clusterCard)
                .matching(NSPredicate(format: "label CONTAINS %@", "\(photoCount)")).firstMatch
            // The groups change a moment after the screen closes, so the first try can be too early.
            for _ in 0 ..< 3 where !card.exists {
                try app.tapElement(AccessibilityID.TabBar.scanner)
                try app.requireElement(AccessibilityID.Scanner.scanButton)
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.requireElement(AccessibilityID.Cleanup.clusterCard)
            }
            #expect(card.exists, "The group does not have \(photoCount) photos")
        }

        private func tiles(in app: XCUIApplication) -> XCUIElementQuery {
            app.buttons.matching(identifier: AccessibilityID.Details.photoTile)
        }

        /// The position of the only tile with the star badge. The badge appears when the
        /// ranking ends, so this waits for it.
        private func bestShot(in app: XCUIApplication, sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
            let marked = tiles(in: app).containing(.image, identifier: "star.fill")
            try #require(
                marked.firstMatch.exists || marked.firstMatch.waitForExistence(timeout: 10),
                "No photo has the Best Shot badge",
                sourceLocation: sourceLocation
            )
            let positions = (0 ..< tiles(in: app).count).filter {
                tiles(in: app).element(boundBy: $0).images["star.fill"].exists
            }
            try #require(positions.count == 1, "Best Shot badges on \(positions)", sourceLocation: sourceLocation)
            return positions[0]
        }

        /// The positions of the photos that can be selected.
        private func otherPhotos(in app: XCUIApplication) throws -> [Int] {
            let bestShot = try bestShot(in: app)
            return (0 ..< tiles(in: app).count).filter { $0 != bestShot }
        }

        /// Also waits until the badge has left the old Best Shot: it fades out.
        private func makeBestShot(_ photo: Int, with action: BestShotAction, in app: XCUIApplication) throws {
            let oldBadge = try tiles(in: app).element(boundBy: bestShot(in: app)).images["star.fill"]
            let tile = tiles(in: app).element(boundBy: photo)
            switch action {
            case .contextMenu: tile.press(forDuration: 1)
            case .swipe: openSwipeButtons(of: tile, toward: .right)
            }
            try requireButton(symbol: "star", in: app).tap()
            #expect(
                !oldBadge.exists || oldBadge.waitForNonExistence(timeout: 5),
                "The old Best Shot still has the badge"
            )
        }

        private enum SwipeDirection { case left, right }

        /// Drags across the tile and holds at the end. After a fast `swipeRight()`, a tile on
        /// iPhone Duo once stayed half open, with no buttons.
        private func openSwipeButtons(of tile: XCUIElement, toward direction: SwipeDirection) {
            let left = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
            let right = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            let (start, end) = direction == .left ? (right, left) : (left, right)
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.2)
        }

        /// A button of a swipe or a context menu, found by its symbol. The buttons of the
        /// closed swipe edge exist too, with no size, so this waits for one that can be tapped.
        private func requireButton(
            symbol: String,
            in app: XCUIApplication,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws -> XCUIElement {
            let button = app.buttons.containing(.image, identifier: symbol).firstMatch
            try #require(
                button.wait(for: \.isHittable, toEqual: true, timeout: 10),
                "No button with the symbol \(symbol)",
                sourceLocation: sourceLocation
            )
            return button
        }

        /// Exactly these photos are selected, and the move button shows their count.
        private func expectSelection(
            _ photos: [Int],
            in app: XCUIApplication,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws {
            let moveButton = app.element(AccessibilityID.Details.moveButton)
            if photos.isEmpty {
                #expect(
                    !moveButton.exists || moveButton.waitForNonExistence(timeout: 5),
                    "The move button is there with no photo selected",
                    sourceLocation: sourceLocation
                )
            } else {
                try app.requireElement(AccessibilityID.Details.moveButton, sourceLocation: sourceLocation)
                #expect(moveButton.label.contains("\(photos.count)"), sourceLocation: sourceLocation)
            }
            let selected = (0 ..< tiles(in: app).count).filter { tiles(in: app).element(boundBy: $0).isSelected }
            #expect(selected == photos, sourceLocation: sourceLocation)
        }
    }
}

extension UITests.ClusterReviewTests {
    /// The Best Shot and the 1 selected photo of the group, read from one snapshot. It checks
    /// the same as `bestShot(in:)` and `expectSelection(_:in:)`, which send a query for each tile.
    private func expectReview(
        bestShot: Int,
        selected: Int,
        in app: XCUIApplication,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        try app.requireElement(AccessibilityID.Details.moveButton, sourceLocation: sourceLocation)
        // The badge appears when the ranking ends, and it fades in.
        let badge = tiles(in: app).element(boundBy: bestShot).images["star.fill"]
        try #require(
            badge.exists || badge.waitForExistence(timeout: 10),
            "Photo \(bestShot) has no Best Shot badge",
            sourceLocation: sourceLocation
        )

        let elements = try app.snapshot().withDescendants
        let photos = elements.filter {
            $0.elementType == .button && $0.identifier == AccessibilityID.Details.photoTile
        }
        let marked = photos.indices.filter { index in
            photos[index].withDescendants.contains { $0.elementType == .image && $0.identifier == "star.fill" }
        }
        let moveButton = elements.first { $0.identifier == AccessibilityID.Details.moveButton }
        #expect(photos.count == 4, sourceLocation: sourceLocation)
        #expect(marked == [bestShot], sourceLocation: sourceLocation)
        #expect(photos.indices.filter { photos[$0].isSelected } == [selected], sourceLocation: sourceLocation)
        #expect(moveButton?.label.contains("1") == true, sourceLocation: sourceLocation)
    }
}

extension XCUIElementSnapshot {
    /// The element and everything in it, in the order of the queries.
    fileprivate var withDescendants: [any XCUIElementSnapshot] {
        [self] + children.flatMap(\.withDescendants)
    }
}

extension XCUIElement {
    /// The page of a page indicator: 2 for the value "page 2 of 4".
    fileprivate var pageNumber: Int? {
        (value as? String)?.split { !$0.isNumber }.first.flatMap { Int($0) }
    }
}
