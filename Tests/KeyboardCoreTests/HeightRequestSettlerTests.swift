import Foundation
import Testing
@testable import KeyboardCore

struct HeightRequestSettlerTests {
    /// Feeds requests a millisecond apart, the pace of the loop in build 25.
    private func answers(_ requests: [Double], context: String = "everyday",
                         step: TimeInterval = 0.001,
                         settler: inout HeightRequestSettler<String>, from start: TimeInterval = 100) -> [Double] {
        requests.enumerated().map { index, height in
            settler.resolve(height, in: context, at: start + Double(index) * step)
        }
    }

    @Test func twoHeightsGoingRoundSettleOnTheTaller() {
        // A closed Duo in the Everyday style: 272 of keys, 34 of inset that
        // UIKit reports at 272 and withdraws at 306.
        var settler = HeightRequestSettler<String>()
        let given = answers([306, 272, 306, 272, 306, 272, 306, 272], settler: &settler)
        #expect(given == [306, 272, 306, 272, 306, 306, 306, 306])
        #expect(settler.isHolding)
    }

    @Test func theRoundCanStartOnTheShorterHeight() {
        var settler = HeightRequestSettler<String>()
        let given = answers([272, 306, 272, 306, 272, 306, 272], settler: &settler)
        #expect(given == [272, 306, 272, 306, 306, 306, 306])
    }

    @Test func aHeightFromBeforeTheRoundIsNotHeld() {
        // A tall panel closes, then the two heights below it go round.
        var settler = HeightRequestSettler<String>()
        let given = answers([472, 272, 306, 272, 306, 272, 306], settler: &settler)
        #expect(given == [472, 272, 306, 272, 306, 306, 306])
    }

    @Test func threeHeightsGoingRoundSettleOnTheTallest() {
        var settler = HeightRequestSettler<String>()
        let given = answers([280, 300, 320, 280, 300, 320, 280, 300, 320, 280], settler: &settler)
        #expect(given == [280, 300, 320, 280, 300, 320, 320, 320, 320, 320])
    }

    @Test func openingAndClosingAPanelIsLeftAlone() {
        var settler = HeightRequestSettler<String>()
        let given = answers([272, 472, 272, 472], settler: &settler)
        #expect(given == [272, 472, 272, 472])
        #expect(!settler.isHolding)
    }

    @Test func slowRepeatsAreLeftAlone() {
        // The same heights, each a half second after the last, are a person's doing.
        var settler = HeightRequestSettler<String>()
        let requests: [Double] = [306, 272, 306, 272, 306, 272, 306, 272]
        let given = answers(requests, step: 0.5, settler: &settler)
        #expect(given == requests)
        #expect(!settler.isHolding)
    }

    @Test func unchangedRequestsDoNotCountAsARound() {
        var settler = HeightRequestSettler<String>()
        let requests: [Double] = [306, 306, 306, 306, 272, 272, 272, 306, 306]
        let given = answers(requests, settler: &settler)
        #expect(given == requests)
        #expect(!settler.isHolding)
    }

    @Test func aDifferentHeightEndsTheHold() {
        var settler = HeightRequestSettler<String>()
        _ = answers([306, 272, 306, 272, 306], settler: &settler)
        #expect(settler.isHolding)
        // The snippet panel opens: honoured, and the shorter height is
        // honoured again afterwards.
        let opened = settler.resolve(506, in: "everyday", at: 101)
        #expect(opened == 506)
        #expect(!settler.isHolding)
        let closed = settler.resolve(272, in: "everyday", at: 102)
        #expect(closed == 272)
    }

    @Test func theHoldLastsUntilSomethingChanges() {
        var settler = HeightRequestSettler<String>()
        _ = answers([306, 272, 306, 272, 306], settler: &settler)
        // Minutes later the keyboard still asks for the shorter height.
        let later = [settler.resolve(272, in: "everyday", at: 400), settler.resolve(306, in: "everyday", at: 401)]
        #expect(later == [306, 306])
        #expect(settler.isHolding)
    }

    @Test func aChangeOfContextStartsAgain() {
        var settler = HeightRequestSettler<String>()
        _ = answers([306, 272, 306, 272, 306], settler: &settler)
        #expect(settler.isHolding)
        // Another style, or a host of another size, has its own heights.
        let changed = settler.resolve(272, in: "code", at: 100.1)
        #expect(changed == 272)
        #expect(!settler.isHolding)
        // Requests made before the change do not count towards a round after it.
        var other = HeightRequestSettler<String>()
        _ = answers([306, 272, 306, 272], settler: &other)
        let after = answers([306, 272], context: "code", settler: &other, from: 100.01)
        #expect(after == [306, 272])
        #expect(!other.isHolding)
    }

    @Test func resetForgetsTheHold() {
        var settler = HeightRequestSettler<String>()
        _ = answers([306, 272, 306, 272, 306], settler: &settler)
        settler.reset()
        #expect(!settler.isHolding)
        let fresh = settler.resolve(272, in: "everyday", at: 100.1)
        #expect(fresh == 272)
    }

    @Test func aClockThatGoesBackwardsDoesNotInventARound() {
        var settler = HeightRequestSettler<String>()
        let times: [TimeInterval] = [50, 50.001, 10, 10.001, 10.002]
        let requests: [Double] = [306, 272, 306, 272, 306]
        let given = zip(requests, times).map { settler.resolve($0, in: "everyday", at: $1) }
        #expect(given == requests)
        #expect(!settler.isHolding)
    }
}
