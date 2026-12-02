import Foundation

public enum SoftLimiter {
    public static func apply(_ x: Float) -> Float {
        let absX = abs(x)
        if absX <= 0.8 {
            return x
        }
        let limited = 0.8 + 0.2 * tanh((absX - 0.8) / 0.2)
        return x < 0 ? -limited : limited
    }

    public static func applyInPlace(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        for i in 0..<count {
            let x = buffer[i]
            if abs(x) > 0.8 {
                buffer[i] = apply(x)
            }
        }
    }
}
