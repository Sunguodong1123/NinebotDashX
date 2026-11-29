import Darwin
import Foundation

enum NinebotSocketError: LocalizedError {
    case portInUse(UInt16)
    case invalidAddress(String)
    case operation(String, Int32)
    case shortWrite(expected: Int, actual: Int)
    case closed

    /// 发送缓冲区满或对端端口暂不可达，丢弃当前数据即可，不需要结束会话
    var isTransient: Bool {
        guard case .operation(_, let code) = self else { return false }
        return code == EAGAIN || code == EWOULDBLOCK || code == ENOBUFS || code == EINTR || code == ECONNREFUSED
    }

    var isRouteUnavailable: Bool {
        guard case .operation(_, let code) = self else { return false }
        return [ENETDOWN, ENETUNREACH, EHOSTUNREACH, EHOSTDOWN, EADDRNOTAVAIL, ENXIO].contains(code)
    }

    var canRetryOpening: Bool {
        if case .portInUse = self { return true }
        return isRouteUnavailable
    }

    var errorDescription: String? {
        switch self {
        case .portInUse(let port):
            "手机 UDP \(port) 已被占用，请先停止其他 App 的仪表投屏。"
        case .invalidAddress(let address):
            CWL("IPv4 地址无效：{1}", [String(describing: address)])
        case .operation(let operation, let code):
            CWL("{1}失败：{2} (errno {3})", [String(describing: operation), String(describing: String(cString: strerror(code))), String(describing: code)])
        case .shortWrite(let expected, let actual):
            CWL("UDP 数据发送不完整：应发送 {1} 字节，实际 {2} 字节", [String(describing: expected), String(describing: actual)])
        case .closed:
            CWL("UDP socket 已关闭")
        }
    }
}
