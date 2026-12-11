//
//  YearSummaryView.swift
//  HealthChart
//
//  「1年の成果」: 選んだ年の主要項目を年間サマリーのカードで表示する。
//  いつでも開けて、年も自由に選べる。
//

import SwiftUI
import HealthKit

/// 1枚の成果カードの内容
struct YearAchievement: Identifiable {
    let id = UUID()
    let icon: String
    let color: Color
    let title: String
    /// 大きく表示するメインの値(例「5,234,000 歩」)
    let headline: String
    /// 補足行(1日平均・ベスト月・前年比・換算など)
    let details: [String]
}

/// 年間サマリーの計算(純関数。テスト対象)
enum YearSummaryBuilder {

    /// 累積型の年間サマリー: 年間合計・1日平均・ベスト月
    static func cumulativeSummary(_ stats: [MonthlyStat], year: Int)
        -> (total: Double, dailyAverage: Double, bestMonth: MonthlyStat?)? {
        let months = stats.filter { $0.year == year && $0.dayCount > 0 }
        guard !months.isEmpty else { return nil }
        let total = months.reduce(0) { $0 + $1.sum }
        let days = months.reduce(0) { $0 + $1.dayCount }
        let best = months.max { ($0.dailyAverage ?? 0) < ($1.dailyAverage ?? 0) }
        return (total, total / Double(days), best)
    }

    /// 離散型の年間サマリー: 年初月と年末月の平均・年平均・年間最小/最大
    static func discreteSummary(_ stats: [MonthlyStat], year: Int)
        -> (first: Double, last: Double, mean: Double, min: Double, max: Double)? {
        let months = stats
            .filter { $0.year == year && $0.average != nil }
            .sorted { $0.month < $1.month }
        guard let first = months.first?.average, let last = months.last?.average else { return nil }
        let averages = months.compactMap(\.average)
        let mean = averages.reduce(0, +) / Double(averages.count)
        let minValue = months.compactMap(\.minValue).min() ?? averages.min() ?? first
        let maxValue = months.compactMap(\.maxValue).max() ?? averages.max() ?? last
        return (first, last, mean, minValue, maxValue)
    }

    /// 前年比(%)。前年が0のときはnil
    static func changePercent(current: Double, previous: Double) -> Double? {
        guard previous != 0 else { return nil }
        return (current - previous) / abs(previous) * 100
    }

    // MARK: - 換算(成果を実感しやすくするお遊び)

    /// 距離(km) → フルマラソン(42.195km)の回数
    static func marathons(km: Double) -> Int {
        Int(km / 42.195)
    }

    /// 消費カロリー(kcal) → おにぎり(約180kcal)の個数
    static func riceBalls(kcal: Double) -> Int {
        Int(kcal / 180)
    }

    /// 上った階数 → 高さ(m)。1階 約3m
    static func climbedMeters(floors: Double) -> Double {
        floors * 3
    }

    /// 上った高さ(m) → 富士山(3,776m)の回数
    static func fujiClimbs(meters: Double) -> Double {
        meters / 3776
    }

    /// 摂取カロリー(kcal) → ごはん茶碗(約250kcal)の杯数
    static func riceBowls(kcal: Double) -> Int {
        Int(kcal / 250)
    }

    /// 水分(L) → お風呂の浴槽(約200L)の杯数
    static func bathtubs(liters: Double) -> Double {
        liters / 200
    }

    /// カフェイン(mg) → コーヒー(1杯約95mg)の杯数
    static func coffeeCups(mg: Double) -> Int {
        Int(mg / 95)
    }
}

struct YearSummaryView: View {

    @AppStorage("startYear") private var startYear = 2014
    @Environment(\.colorScheme) private var colorScheme

    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var achievements: [YearAchievement] = []
    @State private var isLoading = true
    @State private var loadProgress: Double?
    @State private var shareImage: ChartShareImage?

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    private var selectableYears: [Int] {
        Array(min(startYear, currentYear)...currentYear).reversed()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                yearPicker

                if isLoading {
                    VStack(spacing: 12) {
                        if let loadProgress {
                            ProgressView(value: loadProgress)
                                .frame(width: 200)
                            Text("1年分のデータを集計中… \(Int(loadProgress * 100))%")
                                .font(.caption)
                                .foregroundColor(.gray)
                        } else {
                            ProgressView()
                        }
                    }
                    .padding(.top, 120)
                } else if achievements.isEmpty {
                    Text("\(String(year))年の記録がありません")
                        .foregroundColor(.gray)
                        .padding(.top, 120)
                } else {
                    summaryCards
                }
            }
            .padding()
        }
        .background(Color(colorScheme == .dark ? UIColor.systemBackground : UIColor.secondarySystemBackground))
        .navigationTitle("1年の成果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    renderShareImage()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(isLoading || achievements.isEmpty)
            }
        }
        .sheet(item: $shareImage) { item in
            ActivityShareSheet(items: [item.image])
        }
        .task(id: year) {
            await load()
        }
    }

    // MARK: - パーツ

    private var yearPicker: some View {
        HStack {
            Button {
                year -= 1
            } label: {
                Image(systemName: "chevron.left")
                    .fontWeight(.semibold)
            }
            .disabled(year <= selectableYears.last ?? year)

            Spacer()

            Menu {
                ForEach(selectableYears, id: \.self) { candidate in
                    Button {
                        year = candidate
                    } label: {
                        if candidate == year {
                            Label(String(format: "%d年", candidate), systemImage: "checkmark")
                        } else {
                            Text(String(format: "%d年", candidate))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(String(format: "%d年のまとめ", year))
                        .font(.system(.title2, design: .rounded))
                        .fontWeight(.bold)
                    Image(systemName: "chevron.down")
                        .font(.caption)
                }
                .foregroundColor(.primary)
            }

            Spacer()

            Button {
                year += 1
            } label: {
                Image(systemName: "chevron.right")
                    .fontWeight(.semibold)
            }
            .disabled(year >= currentYear)
        }
        .padding(.horizontal, 4)
    }

    private var summaryCards: some View {
        VStack(spacing: 12) {
            if year == currentYear {
                Text("今年はまだ途中です。これまでの記録をまとめました。")
                    .font(.caption)
                    .foregroundColor(.gray)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(achievements) { achievement in
                AchievementCard(achievement: achievement)
            }
        }
    }

    // MARK: - 集計

    private func load() async {
        isLoading = true
        loadProgress = nil
        let targetYear = year
        let result = await buildAchievements(year: targetYear)
        // 年を素早く切り替えると古いタスクが後から完走することがあるため、
        // 集計開始時の年と今の選択が一致するときだけ反映する
        guard targetYear == year else { return }
        achievements = result
        isLoading = false
    }

    /// 成果になりうる項目を順に集計してカードにする。記録のない項目は出さない
    private func buildAchievements(year: Int) async -> [YearAchievement] {
        let items = Health.shared.items
        func item(_ type: HKQuantityTypeIdentifier) -> HealthItem? {
            items.first { $0.type == type }
        }

        // (集計する項目, カードを作る関数)。表示順もこの順
        let builders: [(HKQuantityTypeIdentifier, (HealthItem, [MonthlyStat], Int) -> YearAchievement?)] = [
            (.stepCount, stepsCard),
            (.distanceWalkingRunning, distanceCard),
            (.activeEnergyBurned, energyCard),
            (.appleExerciseTime, exerciseCard),
            (.flightsClimbed, flightsCard),
            (.distanceCycling, cyclingCard),
            (.distanceSwimming, swimmingCard),
            (.dietaryEnergyConsumed, dietaryEnergyCard),
            (.dietaryWater, waterCard),
            (.dietaryCaffeine, caffeineCard),
            (.bodyMass, bodyMassCard),
            (.bodyFatPercentage, bodyFatCard),
            (.restingHeartRate, restingHeartRateCard),
        ]

        let totalSteps = builders.count + 2 // +血圧 +VO2max
        var result: [YearAchievement] = []
        var done = 0
        func step() {
            done += 1
            loadProgress = Double(done) / Double(totalSteps)
        }

        for builder in builders {
            defer { step() }
            guard let healthItem = item(builder.0) else { continue }
            let stats = await HealthStatsService.shared.monthlyStats(for: healthItem, startYear: startYear)
            if let achievement = builder.1(healthItem, stats, year) {
                result.append(achievement)
            }
        }

        // 血圧は2項目(最高/最低)をまとめて1枚にする
        if let systolicItem = item(.bloodPressureSystolic),
           let diastolicItem = item(.bloodPressureDiastolic) {
            let systolicStats = await HealthStatsService.shared.monthlyStats(for: systolicItem, startYear: startYear)
            let diastolicStats = await HealthStatsService.shared.monthlyStats(for: diastolicItem, startYear: startYear)
            if let achievement = bloodPressureCard(systolicItem, systolicStats, diastolicStats, year) {
                result.append(achievement)
            }
        }
        step()

        if let vo2Item = item(.vo2Max) {
            let stats = await HealthStatsService.shared.monthlyStats(for: vo2Item, startYear: startYear)
            if let achievement = vo2MaxCard(vo2Item, stats, year) {
                result.append(achievement)
            }
        }
        step()

        return result
    }

    // MARK: - カード定義

    private func stepsCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.0f")) 歩"]
        if let best = summary.bestMonth, let bestAverage = best.dailyAverage {
            details.append("いちばん歩いた月は\(best.month)月（1日平均 \(formatValue(bestAverage, "%.0f")) 歩）")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) 歩",
                               details: details)
    }

    private func distanceCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.1f")) km"]
        let marathons = YearSummaryBuilder.marathons(km: summary.total)
        if marathons >= 1 {
            details.append("フルマラソン約\(marathons)回分の距離です")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) km",
                               details: details)
    }

    private func energyCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.0f")) kcal"]
        let riceBalls = YearSummaryBuilder.riceBalls(kcal: summary.total)
        if riceBalls >= 1 {
            details.append("おにぎり約\(formatValue(Double(riceBalls), "%.0f"))個分のエネルギーです")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) kcal",
                               details: details)
    }

    private func exerciseCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        let hours = summary.total / 60
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.0f")) 分"]
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(hours, "%.0f")) 時間",
                               details: details)
    }

    private func flightsCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details: [String] = []
        let meters = YearSummaryBuilder.climbedMeters(floors: summary.total)
        let fuji = YearSummaryBuilder.fujiClimbs(meters: meters)
        if fuji >= 1 {
            details.append("高さ約\(formatValue(meters, "%.0f")) m、富士山\(formatValue(fuji, "%.1f"))回分です")
        } else if meters >= 1 {
            details.append("高さ約\(formatValue(meters, "%.0f")) m分を上りました")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) 階",
                               details: details)
    }

    private func cyclingCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details = ["乗った日の平均 \(formatValue(summary.dailyAverage, "%.1f")) km"]
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) km",
                               details: details)
    }

    private func swimmingCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        let headline = summary.total >= 1000
            ? "年間 \(formatValue(summary.total / 1000, "%.1f")) km"
            : "年間 \(formatValue(summary.total, "%.0f")) m"
        var details = ["泳いだ日の平均 \(formatValue(summary.dailyAverage, "%.0f")) m"]
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: headline,
                               details: details)
    }

    private func dietaryEnergyCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.0f")) kcal"]
        let bowls = YearSummaryBuilder.riceBowls(kcal: summary.total)
        if bowls >= 1 {
            details.append("ごはん茶碗 約\(formatValue(Double(bowls), "%.0f"))杯分です")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) kcal",
                               details: details)
    }

    private func waterCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        let liters = summary.total / 1000
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.0f")) mL"]
        let bathtubs = YearSummaryBuilder.bathtubs(liters: liters)
        if bathtubs >= 1 {
            details.append("お風呂の浴槽 約\(formatValue(bathtubs, "%.1f"))杯分です")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(liters, "%.0f")) L",
                               details: details)
    }

    private func caffeineCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.cumulativeSummary(stats, year: year) else { return nil }
        var details = ["1日平均 \(formatValue(summary.dailyAverage, "%.0f")) mg"]
        let cups = YearSummaryBuilder.coffeeCups(mg: summary.total)
        if cups >= 1 {
            details.append("コーヒー約\(formatValue(Double(cups), "%.0f"))杯分のカフェインです")
        }
        appendYearOverYear(&details, stats: stats, current: summary.dailyAverage, year: year)
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "年間 \(formatValue(summary.total, "%.0f")) mg",
                               details: details)
    }

    private func bloodPressureCard(_ item: HealthItem,
                                   _ systolicStats: [MonthlyStat],
                                   _ diastolicStats: [MonthlyStat],
                                   _ year: Int) -> YearAchievement? {
        guard let systolic = YearSummaryBuilder.discreteSummary(systolicStats, year: year),
              let diastolic = YearSummaryBuilder.discreteSummary(diastolicStats, year: year) else { return nil }
        var details: [String] = []
        if let prevSystolic = YearSummaryBuilder.discreteSummary(systolicStats, year: year - 1),
           let prevDiastolic = YearSummaryBuilder.discreteSummary(diastolicStats, year: year - 1) {
            details.append(String(format: "前年の平均から %+.1f / %+.1f mmHg",
                                  systolic.mean - prevSystolic.mean,
                                  diastolic.mean - prevDiastolic.mean))
        }
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "平均 \(formatValue(systolic.mean, "%.0f")) / \(formatValue(diastolic.mean, "%.0f")) mmHg",
                               details: details)
    }

    private func bodyMassCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.discreteSummary(stats, year: year) else { return nil }
        let change = summary.last - summary.first
        var details = [String(format: "年間の変化 %+.1f kg", change)]
        details.append("年間最小 \(formatValue(summary.min, "%.1f")) kg")
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "\(formatValue(summary.first, "%.1f")) kg → \(formatValue(summary.last, "%.1f")) kg",
                               details: details)
    }

    private func bodyFatCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.discreteSummary(stats, year: year) else { return nil }
        let multiplier = item.displayMultiplier
        let first = summary.first * multiplier
        let last = summary.last * multiplier
        let details = [String(format: "年間の変化 %+.1fポイント", last - first)]
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "\(formatValue(first, "%.1f"))% → \(formatValue(last, "%.1f"))%",
                               details: details)
    }

    private func restingHeartRateCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.discreteSummary(stats, year: year) else { return nil }
        var details = ["年間の範囲 \(formatValue(summary.min, "%.0f"))〜\(formatValue(summary.max, "%.0f")) 拍/分"]
        if let previous = YearSummaryBuilder.discreteSummary(stats, year: year - 1) {
            details.append(String(format: "前年の平均から %+.1f 拍/分", summary.mean - previous.mean))
        }
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "平均 \(formatValue(summary.mean, "%.0f")) 拍/分",
                               details: details)
    }

    private func vo2MaxCard(_ item: HealthItem, _ stats: [MonthlyStat], _ year: Int) -> YearAchievement? {
        guard let summary = YearSummaryBuilder.discreteSummary(stats, year: year) else { return nil }
        var details: [String] = []
        let change = summary.last - summary.first
        if abs(change) >= 0.05 {
            details.append(String(format: "年間の変化 %+.1f", change))
        }
        if let previous = YearSummaryBuilder.discreteSummary(stats, year: year - 1) {
            details.append(String(format: "前年の平均から %+.1f", summary.mean - previous.mean))
        }
        return YearAchievement(icon: item.image, color: item.color, title: item.title,
                               headline: "平均 \(formatValue(summary.mean, "%.1f")) mL/kg・分",
                               details: details)
    }

    /// 前年比の行を追加する(前年の記録がある累積項目のみ)。
    /// 今年のような途中の年でも公平になるよう、合計ではなく1日平均で比較する
    private func appendYearOverYear(_ details: inout [String], stats: [MonthlyStat], current: Double, year: Int) {
        guard let previous = YearSummaryBuilder.cumulativeSummary(stats, year: year - 1),
              let percent = YearSummaryBuilder.changePercent(current: current, previous: previous.dailyAverage) else { return }
        details.append(String(format: "前年比 %+.0f%%（1日平均）", percent))
    }

    // MARK: - 共有

    /// カード一式を1枚の画像にして共有する(常にライト配色・白背景)
    @MainActor
    private func renderShareImage() {
        let content = VStack(alignment: .leading, spacing: 12) {
            Text(String(format: "%d年のまとめ", year))
                .font(.system(.title, design: .rounded))
                .fontWeight(.bold)
            Text("ヘルスチャート")
                .font(.caption)
                .foregroundColor(.gray)
            ForEach(achievements) { achievement in
                AchievementCard(achievement: achievement)
            }
        }
        .padding(24)
        .frame(width: 480)
        .background(Color.white)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        if let image = renderer.uiImage {
            shareImage = ChartShareImage(image: image)
        }
    }
}

/// 成果1件ぶんのカード
struct AchievementCard: View {
    let achievement: YearAchievement

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: achievement.icon)
                Text(achievement.title)
                    .fontWeight(.semibold)
            }
            .font(.subheadline)
            .foregroundColor(achievement.color)

            Text(achievement.headline)
                .font(.system(.title2, design: .rounded))
                .fontWeight(.bold)

            ForEach(achievement.details.indices, id: \.self) { index in
                Text(achievement.details[index])
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
    }
}

struct YearSummaryView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            YearSummaryView()
        }
    }
}
