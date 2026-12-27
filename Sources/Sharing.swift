import AppKit
import Network

// Listener and all connection state live on the main queue. The file is an immutable private snapshot.
final class Download: ObservableObject {
  @Published var link: String?
  @Published var expires = Date()
  @Published var active = false
  var listener: NWListener?
  var clients = [ObjectIdentifier: NWConnection]()
  private var reading = Set<ObjectIdentifier>()
  private var snapshot: URL?
  private var expiry: Timer?
  var onError: (String) -> Void = { _ in }
  static func address() throws -> String {
    var ptr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ptr) == 0, let start = ptr else { throw Problem("No network connection.") }
    defer { freeifaddrs(start) }
    var p = ptr
    while let node = p?.pointee {
      p = node.ifa_next
      guard String(cString: node.ifa_name).hasPrefix("en"), let addr = node.ifa_addr,
        addr.pointee.sa_family == AF_INET
      else { continue }
      var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      if getnameinfo(
        addr, socklen_t(addr.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0,
        NI_NUMERICHOST) == 0
      {
        let ip = String(cString: buffer)
        if ip.hasPrefix("192.168.") || ip.hasPrefix("10.")
          || (ip.hasPrefix("172.") && (16...31).contains(Int(ip.split(separator: ".")[1]) ?? 0))
        {
          return ip
        }
      }
    }
    throw Problem("Join a private Wi-Fi or Ethernet network first.")
  }
  func start(snapshot file: URL, seconds: Double, loopback: Bool = false) throws {
    stop()
    let address = try loopback ? "127.0.0.1" : Self.address()
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: .any)
    let server = try NWListener(using: params)
    listener = server
    active = true
    snapshot = file
    expires = Date().addingTimeInterval(seconds)
    let path = "/" + UUID().uuidString + UUID().uuidString
    server.stateUpdateHandler = { [weak self, weak server] state in
      guard let self, let server, self.listener === server else { return }
      switch state {
      case .ready:
        if let port = server.port { self.link = "http://\(address):\(port.rawValue)\(path)" }
      case .failed, .waiting:
        self.stop()
        self.onError(
          "Sharing stopped. Check your private network and Local Network permission, then try again."
        )
      default: break
      }
    }
    server.newConnectionHandler = { [weak self, weak server] client in
      guard let self, let server, self.listener === server, self.clients.count < 8,
        Date() < self.expires
      else {
        client.cancel()
        return
      }
      let id = ObjectIdentifier(client)
      self.clients[id] = client
      self.reading.insert(id)
      DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self, weak client] in
        guard let self, let client, self.reading.contains(id), self.clients[id] === client else {
          return
        }
        client.cancel()
      }
      client.stateUpdateHandler = { [weak self] state in
        switch state {
        case .cancelled, .failed:
          self?.clients[id] = nil
          self?.reading.remove(id)
        default: break
        }
      }
      client.start(queue: .main)
      self.read(client, path, file, Data())
    }
    expiry = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
      self?.stop()
    }
    server.start(queue: .main)
  }
  private func read(_ c: NWConnection, _ path: String, _ file: URL, _ bytes: Data) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
      guard let self, self.clients[ObjectIdentifier(c)] != nil, Date() < self.expires, error == nil,
        let data
      else {
        c.cancel()
        return
      }
      let raw = bytes + data
      guard raw.count <= 8192 else {
        c.cancel()
        return
      }
      let request = String(decoding: raw, as: UTF8.self)
      guard request.contains("\r\n\r\n") else {
        if done { c.cancel() } else { self.read(c, path, file, raw) }
        return
      }
      self.reading.remove(ObjectIdentifier(c))
      guard request.hasPrefix("GET \(path) HTTP/1."),
        let handle = try? FileHandle(forReadingFrom: file)
      else {
        c.send(
          content: Data(
            "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8),
          completion: .contentProcessed { _ in c.cancel() })
        return
      }
      let name =
        file.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        ?? "Download"
      let header =
        "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nX-Content-Type-Options: nosniff\r\nCache-Control: no-store\r\nContent-Disposition: attachment; filename*=UTF-8''\(name)\r\nContent-Length: \(file.bytes)\r\nConnection: close\r\n\r\n"
      self.stream(c, handle, Data(header.utf8))
    }
  }
  private func stream(_ c: NWConnection, _ handle: FileHandle, _ chunk: Data) {
    c.send(
      content: chunk,
      completion: .contentProcessed { [weak self] error in
        guard let self, self.clients[ObjectIdentifier(c)] != nil, error == nil,
          Date() < self.expires, let next = try? handle.read(upToCount: 131072), !next.isEmpty
        else {
          c.cancel()
          return
        }
        self.stream(c, handle, next)
      })
  }
  func stop() {
    listener?.cancel()
    listener = nil
    for c in clients.values { c.forceCancel() }
    clients.removeAll()
    reading.removeAll()
    link = nil
    active = false
    expiry?.invalidate()
    expiry = nil
    if let snapshot { try? fm.removeItem(at: snapshot) }
    snapshot = nil
  }
}

extension Engine {
  func snapshot(_ urls: [URL]) async throws -> URL {
    for f in urls {
      try f.require()
      let v = try f.resourceValues(forKeys: [
        .isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey,
      ])
      guard v.isRegularFile == true, v.isSymbolicLink != true, v.isAliasFile != true else {
        throw Problem("Folders can’t be shared. Create a ZIP first.")
      }
    }
    if urls.count == 1 {
      let file = try Export.copy(urls[0], to: vault.newFolder())
      guard
        (try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).isSymbolicLink
          == false
      else { throw Problem("This file is a link to another file. Share the original.") }
      return file
    }
    return try await run(Recipe(steps: [Step(.zip)]), urls)[0]
  }
}
