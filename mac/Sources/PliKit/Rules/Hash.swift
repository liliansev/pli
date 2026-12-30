/// Nombre stable tiré d'un texte : même personne, même couleur et même doublure partout, sur le web comme sur le Mac.
public func stableHash(_ text: String) -> UInt32 {
    var value: UInt32 = 2_166_136_261
    for unit in text.utf16 { value = (value ^ UInt32(unit)) &* 16_777_619 }
    return value
}

public enum Hue {
    static let all: [Double] = [20, 50, 85, 130, 165, 200, 235, 265, 300, 340]
    public static func of(_ seed: String) -> Double { all[Int(stableHash(seed) % UInt32(all.count))] }
}
