#if !os(macOS)
/// SimDeck is a macOS app. This stub lets the package build on Linux CI,
/// where only the SimDeckCore engine is tested.
@main
enum SimDeckLinuxStub {
    static func main() {
        print("SimDeck runs on macOS only.")
    }
}
#endif
