import AppKit
// usage: crop <in.png> <out.png> <x> <y> <w> <h>   (points from the top-left; a picture is 2 pixels a point;
//        w or h of 0 means "to the edge")
let a = CommandLine.arguments
guard a.count == 7, let data = try? Data(contentsOf: URL(fileURLWithPath: a[1])), let img = NSBitmapImageRep(data: data), let whole = img.cgImage else {
    FileHandle.standardError.write(Data("crop: can't read \(a.count > 1 ? a[1] : "the picture")\n".utf8)); exit(1)
}
let v = a[3...6].map { Int((Double($0) ?? 0) * 2) }
let x = max(0, min(v[0], img.pixelsWide - 2)), y = max(0, min(v[1], img.pixelsHigh - 2))
let w = v[2] <= 0 ? img.pixelsWide - x : min(v[2], img.pixelsWide - x), h = v[3] <= 0 ? img.pixelsHigh - y : min(v[3], img.pixelsHigh - y)
guard let cut = whole.cropping(to: CGRect(x: x, y: y, width: w, height: h)), let png = NSBitmapImageRep(cgImage: cut).representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("crop: can't cut \(a[1])\n".utf8)); exit(1)
}
try! png.write(to: URL(fileURLWithPath: a[2]))
print("\(a[2]): \(w) x \(h) pixels")
