import Foundation
import Testing
@testable import NotchestraCore

@Suite struct MotionTests {
    @Test func springsAreTheOnesOfTheMaster() {
        #expect(Motion.entrada.curve(reduceMotion: false) == .spring(response: 0.35, damping: 0.80))
        #expect(Motion.resposta.curve(reduceMotion: false) == .spring(response: 0.25, damping: 1.00))
        #expect(Motion.troca.curve(reduceMotion: false) == .spring(response: 0.30, damping: 0.90))
        #expect(Motion.cascata.curve(reduceMotion: false) == .spring(response: 0.35, damping: 0.80))
    }

    @Test func reduceMotionTurnsEverythingIntoAShortFade() {
        for motion in Motion.allCases {
            #expect(motion.curve(reduceMotion: true) == .fade(duration: 0.15))
        }
        #expect(Motion.cascadeDelay(index: 4, reduceMotion: true) == 0)
    }

    @Test func cascadeWaits30msPerItem() {
        #expect(Motion.cascadeDelay(index: 0, reduceMotion: false) == 0)
        #expect(abs(Motion.cascadeDelay(index: 3, reduceMotion: false) - 0.09) < 1e-9)
        #expect(Motion.cascadeDelay(index: -2, reduceMotion: false) == 0)
    }
}

@Suite struct MeterReadingTests {
    @Test func levelIsClamped() {
        #expect(MeterReading(level: -1).level == 0)
        #expect(MeterReading(level: 3).level == 1)
        #expect(MeterReading(level: .nan).level == 0)
    }

    @Test func rateFillsOneSegmentPerThreeLines() {
        #expect(MeterReading(rate: 0).level == 0)
        #expect(MeterReading(rate: 7.5, segments: 5).level == 0.5)
        #expect(MeterReading(rate: 100, segments: 5).level == 1)
    }

    @Test func segmentsAreLitPartialOrOff() {
        let reading = MeterReading(level: 0.5) // 2.5 of 5
        #expect((0..<5).map { reading.segment($0, of: 5) } == [.lit, .lit, .partial, .off, .off])
        let low = MeterReading(level: 0.04) // 0.2 of 5
        #expect(low.segment(0, of: 5) == .off)
        #expect(MeterReading(level: 1).segment(4, of: 5) == .lit)
        // Same as the stage meter for the same rate.
        let rate = 8.0
        let meter = LineRate.meter(rate: rate)
        let segments = (0..<5).map { MeterReading(rate: rate).segment($0, of: 5) }
        #expect(segments.filter { $0 == .lit }.count == meter.lit)
        #expect(segments.contains(.partial) == meter.partial)
    }

    @Test func risesFastAndFallsSlowly() {
        #expect(MeterReading.curve(from: 0.2, to: 0.8, reduceMotion: false) == .easeOut(duration: 0.08))
        #expect(MeterReading.curve(from: 0.8, to: 0.2, reduceMotion: false) == .easeOut(duration: 0.6))
        #expect(MeterReading.curve(from: 0.5, to: 0.5, reduceMotion: false) == MotionCurve.none)
        #expect(MeterReading.curve(from: 0, to: 1, reduceMotion: true) == MotionCurve.none)
    }
}

@Suite struct MotionRulesTests {
    @Test func longListsStopWaitingAfterTheLimit() {
        let last = Motion.cascadeDelay(index: Motion.cascadeLimit, reduceMotion: false)
        #expect(Motion.cascadeDelay(index: 500, reduceMotion: false) == last)
        #expect(last < 0.4)
    }

    @Test func itemsThatAppearLateDoNotCascade() {
        #expect(Motion.cascadeDelay(index: 2, elapsed: 0, reduceMotion: false) == 0.06)
        #expect(Motion.cascadeDelay(index: 2, elapsed: Motion.cascadeWindow, reduceMotion: false) == nil)
        #expect(Motion.cascadeDelay(index: 2, elapsed: 0.1, reduceMotion: true) == 0)
    }

    @Test func hoverLiftsBy2PercentAndPressSinks() {
        #expect(Motion.hoverScale(isHovered: true, reduceMotion: false) == 1.02)
        #expect(Motion.hoverScale(isHovered: false, reduceMotion: false) == 1)
        #expect(Motion.hoverScale(isHovered: true, reduceMotion: true) == 1)
        #expect(Motion.pressScale(isPressed: true, reduceMotion: false) < 1)
        #expect(Motion.pressScale(isPressed: true, reduceMotion: true) == 1)
    }
}

@Suite struct SlideDirectionTests {
    let ids = ["a", "b", "c"]

    @Test func followsTheListOrder() {
        #expect(SlideDirection.between("a", "c", in: ids) == .forward)
        #expect(SlideDirection.between("c", "b", in: ids) == .backward)
    }

    @Test func noSlideWithoutTwoListedItems() {
        #expect(SlideDirection.between(nil, "a", in: ids) == SlideDirection.none)
        #expect(SlideDirection.between("a", nil, in: ids) == SlideDirection.none)
        #expect(SlideDirection.between("a", "a", in: ids) == SlideDirection.none)
        #expect(SlideDirection.between("x", "a", in: ids) == SlideDirection.none)
    }

    @Test func comesFromBelowGoingDownAndStillWithReduceMotion() {
        #expect(SlideDirection.forward.entryOffset(reduceMotion: false) == Motion.swapDistance)
        #expect(SlideDirection.backward.entryOffset(reduceMotion: false) == -Motion.swapDistance)
        #expect(SlideDirection.forward.entryOffset(reduceMotion: true) == 0)
        #expect(SlideDirection.none.entryOffset(reduceMotion: false) == 0)
    }
}

@Suite struct MeterBallisticsTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    @Test func risesIn80ms() {
        var meter = MeterBallistics(level: 0, at: start)
        meter.retarget(to: 1, at: start, reduceMotion: false)
        #expect(meter.level(at: start) == 0)
        #expect(meter.level(at: at(0.04)) > 0.5) // ease out: most of the way at half time
        #expect(meter.level(at: at(0.08)) == 1)
        #expect(meter.isSettled(at: at(0.08)))
        #expect(!meter.isSettled(at: at(0.05)))
    }

    @Test func fallsIn600msAndIsSlowerThanItRises() {
        var meter = MeterBallistics(level: 1, at: start)
        meter.retarget(to: 0, at: start, reduceMotion: false)
        #expect(meter.level(at: at(0.08)) > 0.3) // still well up when a rise would be over
        #expect(meter.level(at: at(0.3)) > 0)
        #expect(meter.level(at: at(0.6)) == 0)
        #expect(meter.settlesAt == at(0.6))
    }

    @Test func fallingIsMonotonic() {
        var meter = MeterBallistics(level: 0.8, at: start)
        meter.retarget(to: 0.2, at: start, reduceMotion: false)
        let levels = stride(from: 0.0, through: 0.6, by: 0.05).map { meter.level(at: at($0)) }
        #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 >= $1 })
    }

    @Test func aNewTargetStartsFromTheLevelOnScreen() {
        var meter = MeterBallistics(level: 1, at: start)
        meter.retarget(to: 0, at: start, reduceMotion: false)
        let midway = meter.level(at: at(0.2))
        meter.retarget(to: 1, at: at(0.2), reduceMotion: false)
        #expect(meter.start == midway)
        #expect(meter.level(at: at(0.2)) == midway)
        #expect(meter.duration == MeterReading.rise)
        #expect(meter.level(at: at(0.28)) == 1)
    }

    @Test func staysStillWhenNothingChangesAndJumpsWithReduceMotion() {
        var meter = MeterBallistics(level: 0.4, at: start)
        meter.retarget(to: 0.4, at: at(1), reduceMotion: false)
        #expect(meter.isSettled(at: at(1)))
        meter.retarget(to: 0.9, at: at(2), reduceMotion: true)
        #expect(meter.level(at: at(2)) == 0.9)
        #expect(meter.isSettled(at: at(2)))
    }

    @Test func clampsTheTarget() {
        var meter = MeterBallistics(level: 3, at: start)
        #expect(meter.level(at: start) == 1)
        meter.retarget(to: -2, at: start, reduceMotion: true)
        #expect(meter.target == 0)
    }
}
