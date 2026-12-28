import SwiftUI

private struct FamilyTree: Decodable, Identifiable {
    struct Person: Decodable, Identifiable {
        let id, name, detail, branch: String
        let x, y, width, height: CGFloat
    }
    struct Caption: Decodable {
        let text: String
        let x, y: CGFloat
    }
    struct Edge: Decodable {
        let x, y, endX, endY: CGFloat
        let dashed: Bool
    }
    struct Source: Decodable { let title, text: String }
    let sources: [Source]
    let title, subtitle: String
    let width, height: CGFloat
    let nodes: [Person]
    let labels: [Caption]
    let edges: [Edge]
    var id: String { title }

    static func load() throws -> [Self] {
        guard let url = Bundle.main.url(forResource: "familyTrees", withExtension: "json") else {
            throw Failure(message: "Family tree data not available.")
        }
        return try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
    }
}

struct FamilyTreesView: View {
    @State private var trees: [FamilyTree] = []
    @State private var error: String?
    @State private var query = ""

    var body: some View {
        List {
            if let error { Text(error) }
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            let matches = trees.filter { tree in
                term.isEmpty || tree.title.localizedStandardContains(term) ||
                    tree.nodes.contains { $0.name.localizedStandardContains(term) }
            }
            ForEach(matches) { tree in
                let person = term.isEmpty ? nil : tree.nodes.first { $0.name.localizedStandardContains(term) }
                NavigationLink {
                    FamilyDiagram(tree: tree, focus: person?.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tree.title).font(.headline)
                        Text(person?.name ?? tree.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            if matches.isEmpty && !term.isEmpty && error == nil {
                ContentUnavailableView.search(text: term)
            }
        }
        .navigationTitle("Family tree")
        .searchable(text: $query, prompt: "Name or family tree")
        .task {
            do { trees = try FamilyTree.load() }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct FamilyDiagram: View {
    let tree: FamilyTree
    let focus: String?
    @ScaledMetric(relativeTo: .body) private var baseScale: CGFloat = 1
    @State private var zoom: CGFloat = 1
    @State private var showSources = false
    @State private var selection: FamilyTree.Person?

    private var scale: CGFloat { baseScale }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tree.subtitle).font(.subheadline).foregroundStyle(.secondary).padding()
            Divider()
            let person = tree.nodes.first(where: { $0.id == focus }) ?? tree.nodes.first
            let center = CGPoint(x: ((person?.x ?? 0) + (person?.width ?? 0) / 2) * scale,
                                 y: ((person?.y ?? 0) + (person?.height ?? 0) / 2) * scale)
            FamilyZoomViewport(size: CGSize(width: tree.width * scale, height: tree.height * scale),
                               initialCenter: center, zoom: $zoom) {
                    ZStack(alignment: .topLeading) {
                        Canvas { context, _ in
                            context.scaleBy(x: scale, y: scale)
                            for edge in tree.edges {
                                var path = Path()
                                path.move(to: CGPoint(x: edge.x, y: edge.y))
                                path.addLine(to: CGPoint(x: edge.endX, y: edge.endY))
                                context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1, dash: edge.dashed ? [4, 3] : []))
                            }
                            for label in tree.labels {
                                let text = Text(label.text).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                                context.draw(text, at: CGPoint(x: label.x, y: label.y), anchor: .bottom)
                            }
                        }.accessibilityHidden(true)
                        ForEach(tree.nodes) { person in
                            Button {
                                selection = person
                            } label: {
                                VStack(spacing: 2 * scale) {
                                    Text(person.name).font(.system(size: 15 * scale, weight: .semibold, design: .serif))
                                    if !person.detail.isEmpty {
                                        Text(person.detail).font(.system(size: 10 * scale)).foregroundStyle(.secondary)
                                    }
                                }
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 3 * scale)
                                .frame(width: person.width * scale, height: person.height * scale)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 7))
                                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(person.branch == "cain" ? Color.secondary : Color.accentColor, lineWidth: 1) }
                            }.buttonStyle(.plain)
                                .id(person.id)
                                .position(x: (person.x + person.width / 2) * scale, y: (person.y + person.height / 2) * scale)
                        }
                    }.frame(width: tree.width * scale, height: tree.height * scale)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(tree.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSources = true } label: { Label("Sources", systemImage: "book") }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { zoom = max(0.35, zoom - 0.25) } label: { Label("Extinguishing", systemImage: "minus.magnifyingglass") }.disabled(zoom <= 0.35)
                Spacer()
                Text(zoom, format: .percent.precision(.fractionLength(0))).font(.footnote.monospacedDigit())
                    .accessibilityIdentifier("familyTree.zoom")
                Spacer()
                Button { zoom = min(4, zoom + 0.25) } label: { Label("Zoom", systemImage: "plus.magnifyingglass") }.disabled(zoom >= 4)
            }
        }
        .sheet(isPresented: $showSources) {
            NavigationStack {
                List(tree.sources, id: \.title) { source in
                    Section(source.title) { Text(source.text).font(.system(.body, design: .serif)) }
                }.navigationTitle("Sources · KJV")
                    .toolbar { Button("Close") { showSources = false } }
            }
        }
        .sheet(item: $selection) { person in
            NavigationStack {
                List {
                    if let card = IgeCard.card(person.id) { IgeCardSections(card: card) }
                    else {
                        NameMeaning(id: "tree/" + person.id)
                        if !person.detail.isEmpty { Text(person.detail) }
                        ForEach(tree.sources, id: \.title) { source in
                            Section(source.title) { Text(source.text).font(.system(.body, design: .serif)) }
                        }
                    }
                }
                .navigationTitle(person.name).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Close") { selection = nil } }
            }.presentationDetents([.medium, .large])
        }
    }
}

/// UIScrollView keeps the point between the two fingers fixed while magnifying.
private struct FamilyZoomViewport<Content: View>: UIViewControllerRepresentable {
    let size: CGSize
    let initialCenter: CGPoint
    @Binding var zoom: CGFloat
    @ViewBuilder var content: () -> Content

    func makeUIViewController(context: Context) -> Controller {
        Controller(root: content(), size: size, initialCenter: initialCenter)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.host.rootView = content()
        controller.updateSize(size)
        controller.zoomEnded = { zoom = $0 }
        if !controller.scroll.isZooming && !controller.scroll.isZoomBouncing &&
            abs(controller.scroll.zoomScale - zoom) > 0.001 {
            controller.scroll.setZoomScale(zoom, animated: false)
        }
    }

    final class Controller: UIViewController, UIScrollViewDelegate {
        let scroll = UIScrollView()
        let host: UIHostingController<Content>
        var zoomEnded: ((CGFloat) -> Void)?
        private var diagramSize: CGSize
        private var initialCenter: CGPoint?

        init(root: Content, size: CGSize, initialCenter: CGPoint) {
            self.host = UIHostingController(rootView: root)
            self.diagramSize = size
            self.initialCenter = initialCenter
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func loadView() {
            view = scroll
            scroll.accessibilityIdentifier = "familyTree.canvas"
            scroll.backgroundColor = .systemGroupedBackground
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.minimumZoomScale = 0.35
            scroll.maximumZoomScale = 4
            scroll.delegate = self
            addChild(host)
            host.view.backgroundColor = .clear
            host.view.frame = CGRect(origin: .zero, size: diagramSize)
            scroll.addSubview(host.view)
            host.didMove(toParent: self)
            scroll.contentSize = diagramSize
        }

        func updateSize(_ size: CGSize) {
            guard size != diagramSize else { return }
            diagramSize = size
            host.view.bounds.size = size
            let scaled = CGSize(width: size.width * scroll.zoomScale, height: size.height * scroll.zoomScale)
            host.view.center = CGPoint(x: scaled.width / 2, y: scaled.height / 2)
            scroll.contentSize = scaled
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            guard let point = initialCenter, scroll.bounds.width > 0, scroll.bounds.height > 0 else { return }
            initialCenter = nil
            let x = min(max(0, point.x - scroll.bounds.width / 2), max(0, diagramSize.width - scroll.bounds.width))
            let y = min(max(0, point.y - scroll.bounds.height / 2), max(0, diagramSize.height - scroll.bounds.height))
            scroll.setContentOffset(CGPoint(x: x, y: y), animated: false)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { host.view }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            zoomEnded?(scale)
        }
    }
}
