import Foundation

struct PatternGuideLayout {
    let centerX: Double
    let centerY: Double
    let stepX: Double
    let stepY: Double

    static let fallback = Self(centerX: 0.5, centerY: 0.60, stepX: 0.27, stepY: 0)

    static func initial(for phone: AndroidDevice) -> Self {
        guard phone.modelName == "Galaxy Z Flip7" else { return fallback }
        // Normalized measurements of the Flip7's native pattern view.
        return Self(centerX: 539.5 / 1080, centerY: 1859.5 / 2520,
                    stepX: 223 / 1080, stepY: 223 / 2520)
    }

    static func measure(adb: URL, device: String) async -> Self? {
        // Keep the Android output to the screen and pattern view bounds.
        let command = #"""
        file=$(mktemp /data/local/tmp/mirrorman-pattern.XXXXXXXX) || exit 1
        trap 'rm -f "$file"' 0
        uiautomator dump "$file" >/dev/null 2>&1 || exit 1
        awk '
            {
                gsub(/<node /, "\n<node ")
                lines = split($0, nodes, "\n")
                for (i = 1; i <= lines; ++i) {
                    node = nodes[i]
                    if (node !~ /^<node /) continue
                    if (!root) root = bounds(node)
                    if (node ~ /resource-id="com.android.systemui:id\/(lockPatternView|lock_pattern_view)"/) {
                        print root
                        print bounds(node)
                        exit
                    }
                }
            }
            function bounds(node, value) {
                if (!match(node, /bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"/)) return ""
                value = substr(node, RSTART, RLENGTH)
                gsub(/[^0-9]+/, " ", value)
                return value
            }' "$file"
        """#
        let output = await Bridge.run(adb, ["-s", device, "shell", command],
                                      timeout: 4, requireSuccess: true)
        return normalized(from: output)
    }

    static func normalized(from output: String) -> Self? {
        let rows = output.split(separator: "\n").map { $0.split(whereSeparator: \.isWhitespace).compactMap { Double($0) } }
        guard rows.count == 2, rows.allSatisfy({ $0.count == 4 }),
              rows.joined().allSatisfy(\.isFinite) else { return nil }
        let screen = rows[0]
        let grid = rows[1]
        let width = screen[2] - screen[0]
        let height = screen[3] - screen[1]
        guard width > 0, height > width,
              grid[0] >= screen[0], grid[1] >= screen[1],
              grid[2] <= screen[2], grid[3] <= screen[3],
              grid[2] > grid[0], grid[3] > grid[1] else { return nil }
        let layout = Self(centerX: ((grid[0] + grid[2]) / 2 - screen[0]) / width,
                          centerY: ((grid[1] + grid[3]) / 2 - screen[1]) / height,
                          stepX: (grid[2] - grid[0]) / (3 * width),
                          stepY: (grid[3] - grid[1]) / (3 * height))
        guard (0.05...0.40).contains(layout.stepX),
              (0.02...0.30).contains(layout.stepY) else { return nil }
        return layout
    }

    func adjusted(center: Double?, gap: Double?) -> Self {
        let x = gap ?? stepX
        return Self(centerX: centerX, centerY: center ?? centerY,
                    stepX: x, stepY: stepY * x / stepX)
    }
}
