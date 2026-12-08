import SwiftUI

/// The morning routine. While it runs this is the only thing Morning Focus shows, and every other
/// app (Healthy Minds aside) sits behind the shield. One step is open at a time, in order.
struct RoutineScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            (model.today.done ? Palette.finish : Color.black)
                .ignoresSafeArea()
            if model.today.done {
                FinishedView()
                    .transition(.opacity)
            } else {
                steps
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.6), value: model.today.done)
        .sensoryFeedback(.success, trigger: model.today.doneCount)
    }

    private var steps: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(spacing: 8) {
                    ForEach(RoutineStep.allCases) { step in
                        StepRow(step: step)
                    }
                }
                .padding(.top, 28)
                .animation(.spring(response: 0.5, dampingFraction: 0.86), value: model.today.current)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                .font(.system(size: 12, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Palette.faint)
            HStack(alignment: .firstTextBaseline) {
                Text("Good morning")
                    .font(.system(size: 34, weight: .semibold))
                Spacer()
                Text("\(model.today.doneCount) of \(RoutineStep.allCases.count)")
                    .font(.system(size: 15, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Palette.dim)
                    .contentTransition(.numericText())
            }
            HStack(spacing: 6) {
                ForEach(0..<RoutineStep.allCases.count, id: \.self) { i in
                    Capsule()
                        .fill(i < model.today.doneCount ? Palette.green : Color.white.opacity(0.12))
                        .frame(height: 4)
                }
            }
            .padding(.top, 4)
            .animation(.easeOut(duration: 0.4), value: model.today.doneCount)
        }
        .padding(.top, 18)
    }
}

// MARK: - A step

private struct StepRow: View {
    @EnvironmentObject private var model: AppModel
    let step: RoutineStep

    var body: some View {
        let done = model.today.isDone(step)
        let current = model.today.current == step
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                StepMark(number: step.rawValue + 1, done: done, current: current)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title)
                        .font(.system(size: 19, weight: current ? .semibold : .regular))
                        .foregroundStyle(current || done ? Color.white : Palette.faint)
                    if done, let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Palette.dim)
                    }
                }
                Spacer(minLength: 0)
            }
            if current {
                content
                    .padding(.top, 20)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, current ? 18 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(current ? Palette.card : Color.clear))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(current ? Palette.line : Color.clear, lineWidth: 1))
    }

    private var detail: String? {
        let d = model.today
        switch step {
        case .weight:
            return d.weightKg.map { String(format: "%.1f kg", $0) }
        case .meditation:
            return d.meditationMinutes.map { "\($0) min" } ?? "Done"
        case .skincare:
            return "Cleanser, moisturizer, UV cream"
        case .hairstyle:
            return "Done"
        case .creatine:
            return "Taken"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .weight: WeightStep()
        case .meditation: MeditationStep()
        case .skincare: SkincareStep()
        case .hairstyle: HairstyleStep()
        case .creatine: CreatineStep()
        }
    }
}

private struct StepMark: View {
    let number: Int
    let done: Bool
    let current: Bool

    var body: some View {
        ZStack {
            if done {
                Circle().fill(Palette.green)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Circle().stroke(current ? Color.white : Color.white.opacity(0.22), lineWidth: 1.5)
                Text("\(number)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(current ? Color.white : Palette.faint)
            }
        }
        .frame(width: 30, height: 30)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: done)
    }
}

// MARK: - 1 Weight

private struct WeightStep: View {
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField(model.lastWeight.map { String(format: "%.1f", $0) } ?? "0.0", text: $text)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .focused($focused)
                    .fixedSize()
                Text("kg")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Palette.dim)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }

            Button("Save") {
                guard let kg else { return }
                focused = false
                model.saveWeight(kg)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(kg == nil)

            Text("Goes to HCX Workout.")
                .font(.footnote)
                .foregroundStyle(Palette.faint)
                .frame(maxWidth: .infinity)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { focused = true }
        }
    }

    /// Typed with a comma or a point, 30 to 250 kg.
    private var kg: Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(cleaned), v >= 30, v <= 250 else { return nil }
        return v
    }
}

// MARK: - 2 Meditation

private struct MeditationStep: View {
    @EnvironmentObject private var model: AppModel
    @State private var opening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.healthyMindsShieldedAt != nil {
                Text("Healthy Minds is blocked: it is not one of your routine apps. Meditate anyway, then mark it done. Add it under Morning routine afterwards.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.warn)
            }

            if model.checkingHealth {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Looking for your session")
                        .font(.subheadline)
                        .foregroundStyle(Palette.dim)
                }
            } else {
                Text(model.today.meditationOpenedAt == nil
                     ? "Healthy Minds opens. Come back here when the session ends."
                     : "Finish a session in Healthy Minds. It ticks itself here.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.dim)
            }

            if model.healthyMindsUnreachable {
                Text("Open Healthy Minds from your Home Screen. It is the one other app that opens.")
                    .font(.subheadline)
                    .foregroundStyle(.white)
            }

            Button("Open Healthy Minds") {
                opening = true
                Task {
                    await model.openHealthyMinds()
                    opening = false
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(opening)

            // For when the session never reaches Apple Health and the step does not tick.
            Button("Mark it done by hand") { model.markMeditationDone() }
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 3 Skincare

private struct SkincareStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let at = model.today.skincare
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(Skincare.products.enumerated()), id: \.offset) { i, product in
                Button {
                    model.tickSkincare(i)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            if i < at {
                                Circle().fill(Palette.green)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.black)
                            } else {
                                Circle().stroke(i == at ? Color.white : Color.white.opacity(0.22), lineWidth: 1.5)
                            }
                        }
                        .frame(width: 22, height: 22)
                        .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(product.name)
                                .font(.system(size: 17, weight: .semibold))
                            Text(product.how)
                                .font(.subheadline)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(i == at ? Color.white.opacity(0.07) : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(i != at)
                .opacity(i > at ? 0.75 : 1)
            }
            Text("Tap each one once it is on.")
                .font(.footnote)
                .foregroundStyle(Palette.faint)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
        .animation(.easeOut(duration: 0.25), value: at)
        .sensoryFeedback(.impact(weight: .light), trigger: at)
    }
}

// MARK: - 4 Hairstyle

private struct HairstyleStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Style your hair, then tap below.")
                .font(.subheadline)
                .foregroundStyle(Palette.dim)
            Button("Done") { model.takeHairstyle() }
                .buttonStyle(PrimaryButtonStyle())
        }
    }
}

// MARK: - 5 Creatine

private struct CreatineStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("3-5 g with water.")
                .font(.subheadline)
                .foregroundStyle(Palette.dim)
            Button("Taken") { model.takeCreatine() }
                .buttonStyle(PrimaryButtonStyle())
        }
    }
}

// MARK: - Done

private struct FinishedView: View {
    @EnvironmentObject private var model: AppModel
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: 92, height: 92)
                Image(systemName: "checkmark")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Palette.finish)
            }
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            Text("Morning done")
                .font(.system(size: 38, weight: .semibold))
                .padding(.top, 28)
            Text("Your phone is open.")
                .font(.system(size: 19))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.top, 8)
            Spacer()
            let streak = model.routineStreak
            if streak > 1 {
                Text("\(streak) mornings in a row")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.bottom, 28)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.62).delay(0.2)) { shown = true }
        }
    }
}
