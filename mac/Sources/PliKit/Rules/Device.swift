/// Le nom de l'appareil dans les phrases : le moteur sert à l'app Mac et à l'app iPhone.
public enum Device {
    #if os(iOS)
    public static let this = "cet iPhone"
    #else
    public static let this = "ce Mac"
    #endif
}
