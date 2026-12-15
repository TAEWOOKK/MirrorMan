import AppKit

let args = CommandLine.arguments
let diskImage = args[1]
guard let icon = NSImage(contentsOfFile: args[2]),
      NSWorkspace.shared.setIcon(icon, forFile: diskImage) else {
    fputs("Could not apply the Sideflip installer icon.\n", stderr)
    exit(1)
}

// Finder reads this property list as the file's comment in Get Info.
let comment = try PropertyListSerialization.data(
    fromPropertyList: "Sideflip \(args[3]) · macOS",
    format: .binary,
    options: 0
)
let key = "com.apple.metadata:kMDItemFinderComment"
let result = comment.withUnsafeBytes { bytes in
    setxattr(diskImage, key, bytes.baseAddress, bytes.count, 0, 0)
}
guard result == 0 else {
    perror("Could not save the Sideflip version comment")
    exit(1)
}
