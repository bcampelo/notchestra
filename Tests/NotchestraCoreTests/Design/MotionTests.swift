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
