import AppKit
import ParityCore
import SwiftUI

/// Minimalist, flat hairline Inspector drawer with Auto-Scan Defects, Vision OCR diffs,
/// Ignore Masks, Caliper Measurements, Component Checklist, Spatial Auto-Align,
/// Canvas Backdrop, and Color-Blindness accessibility simulation.
struct InspectorDrawerView: View {
    @Bindable var viewModel: ParityViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var inspectorTabNS
    @Namespace private var onionBlendNS
    @Namespace private var themeNS
    @Namespace private var backdropNS
    @Namespace private var workspaceModeNS
    @Namespace private var sensitivityNS
    @State private var newComponentName: String = ""

    var body: some View {
        VStack(spacing: 0) {
            tabHeader

            Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch viewModel.inspectorTab {
                    case .issues:
                        inspectContent
                    case .controls:
                        tuneContent
                    }
                }
            }

            if viewModel.inspectorTab == .issues {
                Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)
                stickyExportFooter
            }
        }
        .background {
            ZStack {
                ParityMaterialBackdrop(material: .sidebar, blendingMode: .withinWindow)
                ParityTheme.panelBG
            }
        }
    }

    private var tabHeader: some View {
        HStack(spacing: 2) {
            tabButton(.issues, label: "Inspect")
            tabButton(.controls, label: "Adjust")
        }
        .padding(2.5)
        .background(ParityTheme.subtleFill)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .animation(ParityMotion.tab, value: viewModel.inspectorTab)
    }

    private func tabButton(_ tab: InspectorTab, label: String) -> some View {
        let active = viewModel.inspectorTab == tab
        return Button {
            withAnimation(ParityMotion.tab) {
                viewModel.inspectorTab = tab
            }
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: active ? .medium : .regular))
                .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(ParityTheme.activePillBG)
                            .shadow(color: colorScheme == .light ? .black.opacity(0.07) : .clear, radius: 2, y: 1)
                            .matchedGeometryEffect(id: "inspectorTabPill", in: inspectorTabNS)
                    }
                }
        }
        .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 6, active: active))
    }

    // MARK: - Inspect Tab

    @ViewBuilder
    private var inspectContent: some View {
        let hasPair = viewModel.hasBothSources
        let summary = viewModel.globalSummary
        let matchPct = summary.matchPercentage
        let matchTint = hasPair ? ParityTheme.matchColor(matchPct) : ParityTheme.textTertiary
        let isEng = viewModel.isEngineerMode

        // Open typographic Match specimen (zero boxed card wrapper or eyebrow kicker)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(isEng ? "Parity Match" : "Visual Match")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ParityTheme.textSecondary)
                Spacer()
                if hasPair {
                    if isEng {
                        Text(String(format: "MSSIM %.3f", summary.ssim))
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(ParityTheme.textTertiary)
                    } else {
                        Text(HumanTelemetryFormatter.matchStatusLine(
                            matchPercentage: matchPct,
                            defectCount: viewModel.annotations.count
                        ))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ParityTheme.textSecondary)
                    }
                } else {
                    Text(isEng ? "Attach A & B" : "Add A & B")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(ParityTheme.textTertiary)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(hasPair
                     ? (isEng ? String(format: "%.1f%%", matchPct) : HumanTelemetryFormatter.formattedVisualMatchPercentage(matchPct))
                     : "—")
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(hasPair ? ParityTheme.textPrimary : ParityTheme.textTertiary)
                Spacer()
                if hasPair && isEng {
                    Text(summary.psnr < 99.0
                         ? String(format: "ΔE %.2f · %.1f dB", summary.meanDeltaE, summary.psnr)
                         : String(format: "ΔE %.2f · Exact", summary.meanDeltaE))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
            }

            // Sleek 3.5pt Apple-style gauge hairline
            GeometryReader { barGeo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(ParityTheme.subtleFill)
                    if hasPair {
                        Capsule()
                            .fill(matchTint)
                            .frame(width: max(6, barGeo.size.width * CGFloat(min(max(matchPct, 0), 100) / 100.0)))
                            .animation(ParityMotion.panel, value: matchPct)
                    }
                }
            }
            .frame(height: 3.5)

            if isEng && hasPair && (summary.ignoredPixels > 0 || viewModel.ignoreAntialiasing) {
                HStack(spacing: 6) {
                    if !viewModel.ignoreRegions.isEmpty {
                        Text("\(viewModel.ignoreRegions.count) mask\(viewModel.ignoreRegions.count == 1 ? "" : "s") active")
                    }
                    if viewModel.ignoreAntialiasing {
                        Text("AA filtered")
                    }
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(ParityTheme.textTertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)

        sectionDivider

        if viewModel.hasBothSources && summary.sizeMismatch {
            HStack(spacing: 8) {
                Circle()
                    .fill(ParityTheme.statusWarn)
                    .frame(width: 6, height: 6)
                Text(isEng
                     ? "Size differs: \(summary.sizeA.formatted) vs \(summary.sizeB.formatted)"
                     : "Different sizes (\(summary.sizeA.formatted) vs \(summary.sizeB.formatted))")
                    .font(.system(size: 10.5, design: isEng ? .monospaced : .default))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Button {
                    if isEng {
                        withAnimation(ParityMotion.tab) {
                            viewModel.inspectorTab = .controls
                        }
                    } else {
                        viewModel.fitBuildToOriginalSize()
                    }
                } label: {
                    Text(isEng ? "Adjust" : "Fit Size")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, accent: ParityTheme.statusWarn, scaleAmount: 0.94))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(ParityTheme.statusWarn.opacity(0.08))

            sectionDivider
        }

        // Differences / Defects section with 1-click Auto-Scan + Search/Severity Filter
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                sectionTitle(isEng ? "Defects" : "Differences")
                if !viewModel.annotations.isEmpty {
                    Text("\(viewModel.annotations.count)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(ParityTheme.textTertiary)
                }
                Spacer()

                Button {
                    viewModel.autoDetectDefects()
                } label: {
                    HStack(spacing: 4) {
                        if viewModel.isScanningDefects {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "viewfinder.circle")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ParityTheme.refAccent)
                        }
                        Text(viewModel.isScanningDefects
                             ? "Scanning…"
                             : (isEng ? "Auto-Scan" : "Find Changes"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(ParityTheme.textPrimary)
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 4)
                    .background(ParityTheme.elevatedBG)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(ParityTheme.strongHairline, lineWidth: 0.7)
                    )
                }
                .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 6, accent: ParityTheme.refAccent, scaleAmount: 0.955))
                .disabled(!viewModel.hasBothSources || viewModel.isScanningDefects)
                .opacity(viewModel.hasBothSources ? 1 : 0.4)
                .help(isEng ? "Automatically detect defect clusters (⇧⌘A)" : "Automatically highlight visual differences (⇧⌘A)")

                Button {
                    viewModel.isAnnotating.toggle()
                } label: {
                    Text(viewModel.isAnnotating ? "Cancel" : (isEng ? "+ Box" : "+ Note"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(viewModel.isAnnotating ? ParityTheme.statusBad : ParityTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3.5)
                }
                .buttonStyle(ParityTactileButtonStyle(
                    kind: .ghost,
                    cornerRadius: 5,
                    accent: viewModel.isAnnotating ? ParityTheme.statusBad : nil,
                    scaleAmount: 0.94
                ))
            }

            if viewModel.annotations.count >= 2 {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 9.5))
                            .foregroundStyle(ParityTheme.textTertiary)
                        TextField("Filter…", text: $viewModel.defectSearchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(ParityTheme.textPrimary)
                        if !viewModel.defectSearchQuery.isEmpty {
                            Button {
                                viewModel.defectSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(ParityTheme.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                    if isEng {
                        Menu {
                            Button("All Severities") { viewModel.defectSeverityFilter = nil }
                            Divider()
                            ForEach(AnnotationSeverity.allCases) { sev in
                                Button(sev.title) { viewModel.defectSeverityFilter = sev }
                            }
                        } label: {
                            Text(viewModel.defectSeverityFilter?.title ?? "All")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(viewModel.defectSeverityFilter != nil ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 4)
                                .background(ParityTheme.subtleFill)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    Button {
                        viewModel.clearAllAnnotations()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 10))
                            .foregroundStyle(ParityTheme.textTertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, accent: ParityTheme.statusBad, scaleAmount: 0.93))
                }
            }

            let visibleDefects = viewModel.filteredAnnotations
            if viewModel.annotations.isEmpty {
                Text(isEng
                     ? "Click Auto-Scan to find visual defects automatically, or press A to draw a custom box."
                     : "Click Find Changes to spot differences automatically, or press A to mark an area.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else if visibleDefects.isEmpty {
                Text(isEng ? "No defects match the current filter." : "No differences match your search.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textTertiary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visibleDefects.enumerated()), id: \.element.id) { idx, defect in
                        if let binding = bindingForAnnotation(id: defect.id) {
                            let expanded = (viewModel.selectedAnnotationID == defect.id) || (viewModel.selectedAnnotationID == nil && idx == 0)
                            annotationRow(item: binding, isExpanded: expanded)
                                .transition(.opacity.combined(with: .offset(y: 4)))
                            if idx < visibleDefects.count - 1 {
                                Rectangle()
                                    .fill(ParityTheme.hairline)
                                    .frame(height: 0.5)
                                    .padding(.horizontal, 8)
                            }
                        }
                    }
                }
                .animation(ParityMotion.panel, value: visibleDefects.map(\.id))
                .animation(ParityMotion.panel, value: viewModel.selectedAnnotationID)
            }
        }
        .padding(14)

        // Ignore Masks section (Engineer Mode only, shown when active)
        if isEng && !viewModel.ignoreRegions.isEmpty {
            sectionDivider

            let contentSize = viewModel.transform.contentPixelSize(referenceSize: viewModel.activeReferencePixelSize)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle("Ignore Masks (\(viewModel.ignoreRegions.count))")
                    Spacer()
                    Button {
                        viewModel.clearIgnoreRegions()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 10.5))
                            .foregroundStyle(ParityTheme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.94))
                }

                VStack(spacing: 4) {
                    ForEach(viewModel.ignoreRegions) { region in
                        let pr = region.rect.pixelRect(in: contentSize)
                        HStack(spacing: 8) {
                            Image(systemName: "eye.slash")
                                .font(.system(size: 9.5))
                                .foregroundStyle(ParityTheme.textSecondary)
                            Text(region.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ParityTheme.textPrimary)
                            Spacer()
                            Text("\(pr.width)×\(pr.height) px")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(ParityTheme.textTertiary)
                            Button {
                                viewModel.deleteIgnoreRegion(region.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9))
                                    .foregroundStyle(ParityTheme.textTertiary)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, accent: ParityTheme.statusBad, scaleAmount: 0.88))
                        }
                        .padding(.vertical, 2.5)
                    }
                }
            }
            .padding(14)
        }

        // Caliper Measurements section (shown when active)
        if !viewModel.measurements.isEmpty {
            sectionDivider

            let contentSize = viewModel.transform.contentPixelSize(referenceSize: viewModel.activeReferencePixelSize)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle(isEng ? "Caliper (\(viewModel.measurements.count))" : "Measurements (\(viewModel.measurements.count))")
                    Spacer()
                    Button {
                        viewModel.clearMeasurements()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 10.5))
                            .foregroundStyle(ParityTheme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.94))
                }

                VStack(spacing: 4) {
                    ForEach(Array(viewModel.measurements.enumerated()), id: \.element.id) { idx, m in
                        let pm = m.pixelMetrics(in: contentSize)
                        HStack(spacing: 8) {
                            Text("M\(idx + 1)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(ParityTheme.refAccent)
                            Text(pm.compactBadge)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(ParityTheme.textPrimary)
                            Spacer()
                            if isEng {
                                Text("(\(pm.x1),\(pm.y1))→(\(pm.x2),\(pm.y2))")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(ParityTheme.textTertiary)
                            }
                            Button {
                                viewModel.deleteMeasurement(m.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9))
                                    .foregroundStyle(ParityTheme.textTertiary)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, accent: ParityTheme.statusBad, scaleAmount: 0.88))
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            .padding(14)
        }

        if isEng {
            sectionDivider

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Parity Checklist")

                VStack(spacing: 2) {
                    ForEach($viewModel.checklist) { $item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.name)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(ParityTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    item.verdict.cycle()
                                } label: {
                                    Text(item.verdict == .unchecked ? "—" : item.verdict.badgeText)
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(ParityTheme.color(for: item.verdict))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2.5)
                                        .background(ParityTheme.color(for: item.verdict).opacity(item.verdict == .unchecked ? 0.08 : 0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                .buttonStyle(ParityTactileButtonStyle(
                                    kind: .surface,
                                    cornerRadius: 4,
                                    accent: item.verdict == .unchecked ? nil : ParityTheme.color(for: item.verdict),
                                    scaleAmount: 0.92
                                ))

                                Button {
                                    viewModel.deleteChecklistItem(item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .medium))
                                        .foregroundStyle(ParityTheme.textTertiary)
                                        .frame(width: 16, height: 16)
                                }
                                .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, accent: ParityTheme.statusBad, scaleAmount: 0.88))
                                .accessibilityLabel("Remove \(item.name)")
                            }
                            if !item.note.isEmpty {
                                Text(item.note)
                                    .font(.system(size: 10))
                                    .foregroundStyle(ParityTheme.textTertiary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                HStack(spacing: 6) {
                    TextField("Add component…", text: $newComponentName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .onSubmit {
                            viewModel.addChecklistItem(name: newComponentName)
                            newComponentName = ""
                        }
                    if !newComponentName.isEmpty {
                        Button {
                            viewModel.addChecklistItem(name: newComponentName)
                            newComponentName = ""
                        } label: {
                            Text("Add")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(ParityTheme.textPrimary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(ParityTheme.hoverBG)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4, scaleAmount: 0.94))
                    }
                }
                .padding(.top, 4)
            }
            .padding(14)
        }

        sectionDivider

        VStack(alignment: .leading, spacing: 6) {
            sectionTitle(isEng ? "Export Notes" : "Report Notes")
            TextField(
                isEng
                    ? "Optional context included in AI Diff Prompt & report.html…"
                    : "Optional summary included when exporting a report…",
                text: $viewModel.exportNotes,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(ParityTheme.textSecondary)
            .lineLimit(2...4)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(ParityTheme.subtleFill)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .padding(14)
    }

    private func bindingForAnnotation(id: UUID) -> Binding<AnnotationItem>? {
        guard let idx = viewModel.annotations.firstIndex(where: { $0.id == id }) else { return nil }
        return $viewModel.annotations[idx]
    }

    private func annotationRow(item: Binding<AnnotationItem>, isExpanded: Bool) -> some View {
        let val = item.wrappedValue
        let isSelected = viewModel.selectedAnnotationID == val.id
        let isEng = viewModel.isEngineerMode
        let tint = ParityTheme.color(for: val.severity)
        let badgeFill = ParityTheme.badgeFill(for: val.severity)
        let contentSize = viewModel.transform.contentPixelSize(referenceSize: viewModel.activeReferencePixelSize)

        return VStack(alignment: .leading, spacing: isExpanded ? 8 : 4) {
            // Compact scannable row header (always visible)
            HStack(spacing: 7) {
                Text("\(val.index)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(width: 17, height: 17)
                    .background(badgeFill)
                    .clipShape(Circle())

                if isExpanded {
                    TextField("Title", text: item.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .layoutPriority(1)
                } else {
                    Text(val.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(ParityTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }

                if isEng, !isExpanded, let m = val.metrics {
                    Text(String(format: "ΔE %.1f", m.meanDeltaE))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(ParityTheme.textSecondary)
                }

                if isExpanded {
                    if isEng {
                        Button {
                            viewModel.copySingleDefectPrompt(val)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(ParityTheme.textSecondary)
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, accent: ParityTheme.refAccent, scaleAmount: 0.89))
                        .accessibilityLabel("Copy AI fix prompt for defect \(val.index)")
                        .help("Copy targeted AI fix prompt for this defect")
                    }

                    Button {
                        viewModel.deleteAnnotation(val.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(ParityTheme.textTertiary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, accent: ParityTheme.statusBad, scaleAmount: 0.89))
                    .accessibilityLabel("Delete defect \(val.index)")
                }
            }

            // Quiet single-line summary (plain language in Visual mode, token/shift telemetry in Engineer mode)
            if isEng {
                if let m = val.metrics {
                    let tokenDiffers = (m.tokenNameA != m.tokenNameB) || (ColorMath.deltaE(m.displayColorA, m.displayColorB) >= 1.5)
                    HStack(spacing: 5) {
                        if tokenDiffers && (m.tokenNameA != nil || m.tokenNameB != nil) {
                            Text("\(m.tokenNameA ?? m.displayColorA.displayHex) → \(m.tokenNameB ?? m.displayColorB.displayHex)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(ParityTheme.textSecondary)
                                .lineLimit(1)
                        } else if !isExpanded {
                            Text(String(format: "%.0f%% match · %@", m.matchPercentage, val.severity.title))
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.textTertiary)
                                .lineLimit(1)
                        }
                        if let shiftBadge = m.compactShiftBadge {
                            Text("· \(shiftBadge)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(ParityTheme.buildAccent)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 24)
                }
            } else {
                Text(HumanTelemetryFormatter.compactSummary(for: val))
                    .font(.system(size: 11))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .lineLimit(1)
                    .padding(.leading, 24)
            }

            // Progressive disclosure: crops, details & note only when expanded
            if isExpanded {
                let cropA = viewModel.alignedCropCGImage(for: val.rect, slot: .reference)
                let cropB = viewModel.alignedCropCGImage(for: val.rect, slot: .build)

                if cropA != nil || cropB != nil {
                    HStack(spacing: 6) {
                        cropThumb(cropA, label: isEng ? "A" : "Before", dot: ParityTheme.refAccentText)
                        cropThumb(cropB, label: isEng ? "B" : "After", dot: ParityTheme.buildAccent)
                    }
                    .padding(.top, 2)
                }

                if isEng {
                    HStack(spacing: 6) {
                        Picker("", selection: item.severity) {
                            ForEach(AnnotationSeverity.allCases) { sev in
                                Text(sev.title).tag(sev)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .frame(width: 86)

                        Spacer(minLength: 4)

                        if val.metrics != nil {
                            let pr = val.rect.pixelRect(in: contentSize)
                            Text("\(pr.x),\(pr.y) · \(pr.width)×\(pr.height)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(ParityTheme.textTertiary)
                                .lineLimit(1)
                        }
                    }

                    if let m = val.metrics {
                        HStack(spacing: 5) {
                            swatch(m.displayColorA)
                            Text("→")
                                .font(.system(size: 9))
                                .foregroundStyle(ParityTheme.textTertiary)
                            swatch(m.displayColorB)
                            Spacer(minLength: 4)
                            Text(String(format: "ΔE %.1f · %.0f%%", m.meanDeltaE, m.matchPercentage))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(ParityTheme.textSecondary)
                        }

                        let radiusDiff = m.formattedCornerRadiusDiff
                        let showWCAG = m.hasSignificantContrastChange && m.contrastRatioA != nil && m.contrastRatioB != nil
                        if radiusDiff != nil || showWCAG {
                            HStack(spacing: 6) {
                                if let rDiff = radiusDiff {
                                    Text("R \(rDiff)")
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(ParityTheme.textSecondary)
                                }
                                if showWCAG, let cA = m.contrastRatioA, let cB = m.contrastRatioB {
                                    let wcagFailed = cB < 4.5 && cB < cA
                                    let apcaFailed: Bool = {
                                        guard let lcA = m.apcaContrastA, let lcB = m.apcaContrastB else { return false }
                                        return abs(lcB) < 60.0 && abs(lcB) < abs(lcA)
                                    }()
                                    let apcaImprovedOrStrong: Bool = {
                                        guard let lcA = m.apcaContrastA, let lcB = m.apcaContrastB else { return false }
                                        return cB >= 4.5 && abs(lcB) >= max(60.0, abs(lcA))
                                    }()
                                    let wcagTint: Color = wcagFailed
                                        ? ParityTheme.statusBad
                                        : (apcaFailed ? ParityTheme.statusWarn : (apcaImprovedOrStrong ? ParityTheme.refAccentText : ParityTheme.statusWarn))
                                    let apcaSuffix: String = {
                                        guard let lcA = m.apcaContrastA, let lcB = m.apcaContrastB else { return "" }
                                        return String(format: " · Lc %+.0f → %+.0f", lcA, lcB)
                                    }()
                                    Text(String(
                                        format: "WCAG %.1f → %.1f %@%@",
                                        cA, cB, ColorMath.wcagRating(for: cB), apcaSuffix
                                    ))
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(wcagTint)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                }
                            }
                        }

                        if let ocr = m.ocrDiffSummary, !ocr.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "text.viewfinder")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(ParityTheme.statusGood)
                                Text(ocr)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(ParityTheme.textPrimary)
                                    .lineLimit(2)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ParityTheme.statusGood.opacity(colorScheme == .light ? 0.08 : 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                } else if let m = val.metrics {
                    let chips = HumanTelemetryFormatter.detailChips(for: m)
                    if !chips.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(chips, id: \.self) { chip in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(chip.contains("contrast") ? ParityTheme.statusWarn : ParityTheme.refAccent)
                                        .frame(width: 4.5, height: 4.5)
                                    Text(chip)
                                        .font(.system(size: 11))
                                        .foregroundStyle(ParityTheme.textPrimary)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }

                    if m.effectiveColorDriftDeltaE >= 3.0 {
                        HStack(spacing: 6) {
                            Text("Colors")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.textTertiary)
                            Circle()
                                .fill(ParityTheme.color(for: m.displayColorA))
                                .frame(width: 10, height: 10)
                                .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(ParityTheme.textTertiary)
                            Circle()
                                .fill(ParityTheme.color(for: m.displayColorB))
                                .frame(width: 10, height: 10)
                                .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.6))
                            Spacer()
                        }
                    }
                }

                TextField(isEng ? "Note for AI agent…" : "Add a comment…", text: item.note, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .lineLimit(1...8)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, isExpanded ? 11 : 9)
        .modifier(DefectCardInteractiveModifier(tint: tint, isSelected: isSelected || isExpanded) {
            viewModel.focusAnnotation(val)
        })
    }

    private func cropThumb(_ cgImage: CGImage?, label: String, dot: Color) -> some View {
        ZStack(alignment: .topLeading) {
            if let cgImage {
                Image(decorative: cgImage, scale: 2.0)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 50)
            } else {
                Color.clear.frame(height: 50)
            }
            Text(label)
                .font(.system(size: label.count == 1 ? 8 : 8.5, weight: .semibold, design: label.count == 1 ? .monospaced : .default))
                .foregroundStyle(dot)
                .padding(.horizontal, label.count == 1 ? 4 : 5)
                .padding(.vertical, 1.5)
                .background(ParityTheme.elevatedBG.opacity(0.90))
                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                .padding(3.5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(ParityTheme.canvasBG)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
        )
    }

    private func swatch(_ c: RGBAColor) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(ParityTheme.color(for: c))
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(ParityTheme.strongHairline, lineWidth: 0.5))
            Text(c.displayHex)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(ParityTheme.textSecondary)
        }
    }

    private var stickyExportFooter: some View {
        let isEng = viewModel.isEngineerMode
        return VStack(spacing: 6) {
            Button {
                if isEng {
                    viewModel.copyAIPromptToClipboard()
                } else {
                    viewModel.exportVisualReportWithSavePanel()
                }
            } label: {
                HStack {
                    Text(isEng ? "Copy AI Fix Prompt" : "Export Visual Report…")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Text(isEng ? "⌘E" : "⇧⌘E")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .opacity(0.8)
                }
                .foregroundStyle(ParityTheme.primaryActionInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 8.5)
                .background(ParityTheme.primaryActionFill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .primary, cornerRadius: 8))
            .disabled(!viewModel.hasAnySource)
            .opacity(viewModel.hasAnySource ? 1 : 0.4)

            Button {
                if isEng {
                    viewModel.exportBundleWithSavePanel()
                } else {
                    viewModel.saveRenderedViewPNG()
                }
            } label: {
                HStack {
                    Text(isEng ? "Export Standalone Report…" : "Save Comparison Image…")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Text(isEng ? "⇧⌘E" : "⌘S")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(ParityTheme.textTertiary)
                }
                .foregroundStyle(ParityTheme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7.5)
                .background(ParityTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(ParityTheme.hairline, lineWidth: 0.5)
                )
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 8, scaleAmount: 0.975))
            .disabled(!viewModel.hasAnySource)
            .opacity(viewModel.hasAnySource ? 1 : 0.4)
        }
        .padding(14)
    }

    // MARK: - Tune Tab (Flat Hairline Sections on Native .sidebar Vibrancy)

    @ViewBuilder
    private var tuneContent: some View {
        if viewModel.isEngineerMode {
            engineerTuneContent
        } else {
            visualTuneContent
        }
    }

    private var workspaceModeRow: some View {
        HStack {
            Text("Studio Mode")
                .font(.system(size: 11.5))
                .foregroundStyle(ParityTheme.textSecondary)
            Spacer()
            HStack(spacing: 2) {
                ForEach(WorkspaceMode.allCases) { wm in
                    let active = viewModel.workspaceMode == wm
                    Button {
                        withAnimation(ParityMotion.tab) {
                            viewModel.setWorkspaceMode(wm, persist: true)
                        }
                    } label: {
                        Text(wm.title)
                            .font(.system(size: 10.5, weight: active ? .medium : .regular))
                            .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(ParityTheme.activePillBG)
                                        .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                        .matchedGeometryEffect(id: "workspaceModePill", in: workspaceModeNS)
                                }
                            }
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                }
            }
            .padding(2)
            .background(ParityTheme.subtleFill)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
            .animation(ParityMotion.tab, value: viewModel.workspaceMode)
        }
    }

    private var visualTuneContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Comparison")

                if viewModel.mode == .onionSkin {
                    minimalSlider("Overlay Opacity", valueText: "\(Int(viewModel.onionOpacity * 100))%", value: $viewModel.onionOpacity, range: 0...1, defaultValue: 0.5)
                }

                HStack {
                    Text("Sensitivity")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    let currentPreset = SensitivityPreset.nearest(for: viewModel.diffThreshold)
                    HStack(spacing: 2) {
                        ForEach(SensitivityPreset.allCases) { preset in
                            let active = currentPreset == preset
                            Button {
                                withAnimation(ParityMotion.tab) {
                                    viewModel.diffThreshold = preset.thresholdDeltaE
                                }
                            } label: {
                                Text(preset.title)
                                    .font(.system(size: 10.5, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background {
                                        if active {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(ParityTheme.activePillBG)
                                                .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                                .matchedGeometryEffect(id: "sensitivityPill", in: sensitivityNS)
                                        }
                                    }
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .animation(ParityMotion.tab, value: currentPreset)
                }

                HStack(spacing: 8) {
                    Text("Layer Alignment")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()

                    Button {
                        viewModel.autoAlignSpatialOffset()
                    } label: {
                        HStack(spacing: 4) {
                            if viewModel.isAutoAligning {
                                ProgressView().controlSize(.mini)
                            }
                            Text(viewModel.isAutoAligning ? "Aligning…" : "Align Layers")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: ParityTheme.refAccent, scaleAmount: 0.955))
                    .disabled(!viewModel.hasBothSources || viewModel.isAutoAligning)
                    .opacity(viewModel.hasBothSources ? 1 : 0.4)

                    if viewModel.transform.buildOffsetPixels != .zero || abs(viewModel.transform.buildScale - 1.0) > 0.001 {
                        Button {
                            viewModel.resetSpatialAlignmentOnly()
                        } label: {
                            Text("Reset")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.textSecondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, scaleAmount: 0.94))
                    }
                }
            }
            .padding(14)

            sectionDivider

            VStack(alignment: .leading, spacing: 11) {
                sectionTitle("Appearance")

                HStack {
                    Text("Theme")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(AppearanceMode.allCases) { mode in
                            let active = viewModel.appearance == mode
                            Button {
                                withAnimation(ParityMotion.tab) {
                                    viewModel.appearance = mode
                                }
                            } label: {
                                Text(mode.title)
                                    .font(.system(size: 10.5, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background {
                                        if active {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(ParityTheme.activePillBG)
                                                .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                                .matchedGeometryEffect(id: "themePill", in: themeNS)
                                        }
                                    }
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .animation(ParityMotion.tab, value: viewModel.appearance)
                }

                HStack {
                    Text("Backdrop")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(CanvasBackdrop.allCases) { backdrop in
                            let active = viewModel.canvasBackdrop == backdrop
                            Button {
                                withAnimation(ParityMotion.tab) {
                                    viewModel.canvasBackdrop = backdrop
                                }
                            } label: {
                                Text(backdrop.title)
                                    .font(.system(size: 10, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 4)
                                    .background {
                                        if active {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(ParityTheme.activePillBG)
                                                .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                                .matchedGeometryEffect(id: "backdropPill", in: backdropNS)
                                        }
                                    }
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .animation(ParityMotion.tab, value: viewModel.canvasBackdrop)
                }
            }
            .padding(14)

            sectionDivider

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Experience")
                workspaceModeRow
                Text("Switch to Engineer (⌥⌘E) for color metrics, design tokens, accessibility contrast, window trim & AI fix prompts.")
                    .font(.system(size: 11))
                    .foregroundStyle(ParityTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var engineerTuneContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(viewModel.flickerEnabled ? "Flicker Comparison" : "Comparison · \(viewModel.mode.title)")

                if viewModel.mode == .onionSkin && !viewModel.flickerEnabled {
                    minimalSlider("Onion Opacity", valueText: "\(Int(viewModel.onionOpacity * 100))%", value: $viewModel.onionOpacity, range: 0...1, defaultValue: 0.5)

                    HStack {
                        Text("Onion Blend")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParityTheme.textSecondary)
                        Spacer()
                        HStack(spacing: 2) {
                            ForEach(OnionBlendStyle.allCases, id: \.self) { style in
                                let active = viewModel.onionStyle == style
                                Button {
                                    withAnimation(ParityMotion.tab) {
                                        viewModel.onionStyle = style
                                    }
                                } label: {
                                    Text(style == .normal ? "Alpha" : "Difference")
                                        .font(.system(size: 10.5, weight: active ? .medium : .regular))
                                        .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background {
                                            if active {
                                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    .fill(ParityTheme.activePillBG)
                                                    .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                                    .matchedGeometryEffect(id: "onionBlendPill", in: onionBlendNS)
                                            }
                                        }
                                }
                                .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                            }
                        }
                        .padding(2)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                        .animation(ParityMotion.tab, value: viewModel.onionStyle)
                    }
                }

                if viewModel.flickerEnabled {
                    minimalSlider("Flicker Rate", valueText: String(format: "%.1f Hz", viewModel.flickerHz), value: $viewModel.flickerHz, range: 1.0...10.0, defaultValue: 4.0)
                }

                minimalSlider("CIE ΔE Threshold", valueText: String(format: "%.1f", viewModel.diffThreshold), value: $viewModel.diffThreshold, range: 0.0...20.0, defaultValue: 2.5)
                if viewModel.mode == .diffHeatmap {
                    minimalSlider("Heatmap Gain", valueText: String(format: "%.1f×", viewModel.diffAmplification), value: $viewModel.diffAmplification, range: 0.5...8.0, defaultValue: 3.0)
                }

                Toggle("Use CIEDE2000 (ΔE₀₀) metric", isOn: $viewModel.useCIEDE2000)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Ignore 1px antialiasing fringes", isOn: $viewModel.ignoreAntialiasing)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .padding(14)

            sectionDivider

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    sectionTitle("Alignment (Build B)")
                    Spacer()

                    Button {
                        viewModel.autoAlignSpatialOffset()
                    } label: {
                        HStack(spacing: 4) {
                            if viewModel.isAutoAligning {
                                ProgressView().controlSize(.mini)
                            }
                            Text(viewModel.isAutoAligning ? "Aligning…" : "Auto-Align")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(ParityTheme.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(ParityTheme.subtleFill)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 5, accent: ParityTheme.buildAccent, scaleAmount: 0.955))
                    .disabled(!viewModel.hasBothSources || viewModel.isAutoAligning)
                    .opacity(viewModel.hasBothSources ? 1 : 0.4)
                    .help("Automatically find best 2D pixel alignment (⇧⌘G)")

                    Button {
                        viewModel.resetSpatialAlignmentOnly()
                    } label: {
                        Text("Reset")
                            .font(.system(size: 10.5))
                            .foregroundStyle(ParityTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 5, scaleAmount: 0.94))
                }

                HStack(spacing: 8) {
                    nudgeControl("X", value: viewModel.transform.buildOffsetPixels.x) { viewModel.nudgeBuildOffset(dx: $0, dy: 0) }
                    nudgeControl("Y", value: viewModel.transform.buildOffsetPixels.y) { viewModel.nudgeBuildOffset(dx: 0, dy: $0) }
                }

                minimalSlider(
                    "Scale",
                    valueText: String(format: "%.3f×", viewModel.transform.buildScale),
                    value: Binding(
                        get: { viewModel.transform.buildScale },
                        set: {
                            viewModel.transform.buildScale = $0
                            viewModel.syncRendererUniforms()
                            viewModel.scheduleDiffAnalysis(debounced: true)
                        }
                    ),
                    range: 0.5...1.5,
                    defaultValue: 1.0
                )
            }
            .padding(14)

            sectionDivider

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionTitle("Window Trim")
                    Spacer()
                    if viewModel.trimPresetA != .none || viewModel.trimPresetB != .none {
                        Button {
                            viewModel.applyTrimPreset(.none, to: .reference)
                            viewModel.applyTrimPreset(.none, to: .build)
                        } label: {
                            Text("Clear")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ParityTheme.textSecondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                        }
                        .buttonStyle(ParityTactileButtonStyle(kind: .ghost, cornerRadius: 4, scaleAmount: 0.94))
                    }
                }
                trimRow("Reference A", selection: Binding(
                    get: { viewModel.trimPresetA },
                    set: { viewModel.applyTrimPreset($0, to: .reference) }
                ))
                trimRow("Build B", selection: Binding(
                    get: { viewModel.trimPresetB },
                    set: { viewModel.applyTrimPreset($0, to: .build) }
                ))

                DisclosureGroup {
                    VStack(spacing: 8) {
                        trimSlider("B Top", value: Binding(
                            get: { viewModel.transform.trimB.top },
                            set: { viewModel.transform.trimB.top = $0; viewModel.syncRendererUniforms(); viewModel.scheduleDiffAnalysis(debounced: true) }
                        ))
                        trimSlider("B Bottom", value: Binding(
                            get: { viewModel.transform.trimB.bottom },
                            set: { viewModel.transform.trimB.bottom = $0; viewModel.syncRendererUniforms(); viewModel.scheduleDiffAnalysis(debounced: true) }
                        ))
                        trimSlider("B Left", value: Binding(
                            get: { viewModel.transform.trimB.left },
                            set: { viewModel.transform.trimB.left = $0; viewModel.syncRendererUniforms(); viewModel.scheduleDiffAnalysis(debounced: true) }
                        ))
                        trimSlider("B Right", value: Binding(
                            get: { viewModel.transform.trimB.right },
                            set: { viewModel.transform.trimB.right = $0; viewModel.syncRendererUniforms(); viewModel.scheduleDiffAnalysis(debounced: true) }
                        ))
                    }
                    .padding(.top, 6)
                } label: {
                    Text("Custom Crop (Build B)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ParityTheme.textSecondary)
                }
            }
            .padding(14)

            sectionDivider

            VStack(alignment: .leading, spacing: 11) {
                sectionTitle("Canvas & Accessibility")

                HStack {
                    Text("Backdrop")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(CanvasBackdrop.allCases) { backdrop in
                            let active = viewModel.canvasBackdrop == backdrop
                            Button {
                                withAnimation(ParityMotion.tab) {
                                    viewModel.canvasBackdrop = backdrop
                                }
                            } label: {
                                Text(backdrop.title)
                                    .font(.system(size: 10, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 4)
                                    .background {
                                        if active {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(ParityTheme.activePillBG)
                                                .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                                .matchedGeometryEffect(id: "backdropPill", in: backdropNS)
                                        }
                                    }
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .animation(ParityMotion.tab, value: viewModel.canvasBackdrop)
                }

                HStack {
                    Text("Color Vision")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    Picker("", selection: $viewModel.colorBlindnessMode) {
                        ForEach(ColorBlindnessMode.allCases) { cvd in
                            Text(cvd.title).tag(cvd)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 158)
                }
            }
            .padding(14)

            sectionDivider

            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Workspace & Theme")

                workspaceModeRow

                HStack {
                    Text("Theme")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(AppearanceMode.allCases) { mode in
                            let active = viewModel.appearance == mode
                            Button {
                                withAnimation(ParityMotion.tab) {
                                    viewModel.appearance = mode
                                }
                            } label: {
                                Text(mode.title)
                                    .font(.system(size: 10.5, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background {
                                        if active {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(ParityTheme.activePillBG)
                                                .shadow(color: colorScheme == .light ? .black.opacity(0.08) : .clear, radius: 1.5, y: 1)
                                                .matchedGeometryEffect(id: "themePill", in: themeNS)
                                        }
                                    }
                            }
                            .buttonStyle(ParityTactileButtonStyle(kind: .segment, cornerRadius: 5, active: active))
                        }
                    }
                    .padding(2)
                    .background(ParityTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    .animation(ParityMotion.tab, value: viewModel.appearance)
                }

                HStack {
                    Text("Design Tokens")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    Menu {
                        Button("Off") { viewModel.clearTokenMap() }
                        Button("Tailwind Preset (244 colors)") { viewModel.enableTailwindTokenPreset() }
                        Divider()
                        Button("Load JSON / CSS Tokens…") { viewModel.loadTokenMapWithPanel() }
                    } label: {
                        Text(viewModel.tokenMapName ?? "Off")
                            .font(.system(size: 10.5, weight: viewModel.tokenMap != nil ? .medium : .regular))
                            .foregroundStyle(viewModel.tokenMap != nil ? ParityTheme.textPrimary : ParityTheme.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(ParityTheme.subtleFill)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ParityTheme.hairline, lineWidth: 0.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                HStack {
                    Text("Web Viewport")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParityTheme.textSecondary)
                    Spacer()
                    Picker("", selection: $viewModel.devicePreset) {
                        ForEach(DevicePreset.allCases) { preset in
                            let suffix = preset == .custom
                                ? "\(viewModel.customViewportWidth)×\(viewModel.customViewportHeight) @\(Int(viewModel.customViewportScale))x"
                                : preset.summary
                            Text("\(preset.title) · \(suffix)").tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 158)
                }

                Toggle("Auto-reload changed files", isOn: $viewModel.watchLocalFiles)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Emulate prefers-reduced-motion", isOn: $viewModel.emulateReducedMotion)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .padding(14)
        }
    }

    // MARK: - Helpers

    private var sectionDivider: some View {
        Rectangle().fill(ParityTheme.hairline).frame(height: 0.5)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(ParityTheme.textSecondary)
    }

    private func minimalSlider(
        _ title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParityTheme.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ParityTheme.textPrimary)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if let defaultValue {
                    ParityHaptics.tap()
                    value.wrappedValue = defaultValue
                }
            }
            .help(defaultValue != nil ? "Double-click to reset to default" : "")

            Slider(value: value, in: range)
                .controlSize(.small)
                .tint(ParityTheme.textPrimary)
        }
    }

    private func nudgeControl(_ axis: String, value: Double, step: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(axis)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(ParityTheme.textTertiary)
            Spacer()
            Button { step(-1) } label: {
                Image(systemName: "minus")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .background(ParityTheme.hoverBG)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4, accent: ParityTheme.buildAccent, scaleAmount: 0.89))
            Text(String(format: "%+.0f", value))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .frame(minWidth: 28)
            Button { step(1) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .background(ParityTheme.hoverBG)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(ParityTactileButtonStyle(kind: .surface, cornerRadius: 4, accent: ParityTheme.buildAccent, scaleAmount: 0.89))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(ParityTheme.subtleFill)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func trimSlider(_ label: String, value: Binding<Double>) -> some View {
        minimalSlider(
            label,
            valueText: String(format: "%.1f%%", value.wrappedValue * 100.0),
            value: value,
            range: 0.0...0.35,
            defaultValue: 0.0
        )
    }

    private func trimRow(_ label: String, selection: Binding<WindowTrimPreset>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(ParityTheme.textSecondary)
            Spacer()
            Picker("", selection: selection) {
                ForEach(WindowTrimPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .frame(width: 155)
        }
    }
}

private struct DefectCardInteractiveModifier: ViewModifier {
    let tint: Color
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var isHovered = false
    @State private var tapFlash = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        content
            .background(
                shape.fill(
                    isSelected
                        ? ParityTheme.selectionTint
                        : (isHovered ? ParityTheme.hoverBG : Color.clear)
                )
            )
            .clipShape(shape)
            .scaleEffect(tapFlash && !ParityMotion.reduceMotion ? 0.992 : 1.0)
            .animation(ParityMotion.press, value: tapFlash)
            .animation(ParityMotion.hover, value: isHovered)
            .animation(ParityMotion.micro, value: isSelected)
            .onHover { isHovered = $0 }
            .onTapGesture {
                ParityHaptics.tap()
                tapFlash = true
                onSelect()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(115))
                    tapFlash = false
                }
            }
    }
}
