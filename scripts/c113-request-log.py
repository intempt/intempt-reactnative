#!/usr/bin/env python3
"""Make the generated example app log what the native SDK sends. Usage: c113-request-log.py <ios dir>

The URLProtocol forwards each request to the real server and relays the real answer; it records
path, status, the app id header and the length of the Source credential, never the credential.
"""

import re
import sys
from pathlib import Path

REGISTER = "URLProtocol.registerClass(C113RequestLog.self)"

SWIFT = r"""

final class C113RequestLog: URLProtocol, @unchecked Sendable {
  private static let lock = NSLock()
  private var c113Task: URLSessionDataTask?

  override class func canInit(with request: URLRequest) -> Bool {
    request.url?.host == "api.intempt.com"
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    var outgoing = request
    // URLSession hands a protocol the body as a stream.
    if outgoing.httpBody == nil, let stream = outgoing.httpBodyStream {
      outgoing.httpBody = Self.drain(stream)
    }
    let sent = outgoing
    // An ephemeral session ignores registered protocols, so this does not recurse.
    let session = URLSession(configuration: .ephemeral)
    c113Task = session.dataTask(with: sent) { data, response, error in
      Self.note(sent, (response as? HTTPURLResponse)?.statusCode ?? -1)
      if let error {
        self.client?.urlProtocol(self, didFailWithError: error)
        return
      }
      if let response {
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      }
      if let data { self.client?.urlProtocol(self, didLoad: data) }
      self.client?.urlProtocolDidFinishLoading(self)
    }
    c113Task?.resume()
    session.finishTasksAndInvalidate()
  }

  override func stopLoading() { c113Task?.cancel() }

  private static func drain(_ stream: InputStream) -> Data {
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    stream.open()
    defer { stream.close() }
    while true {
      let count = stream.read(&buffer, maxLength: buffer.count)
      if count <= 0 { return data }
      data.append(buffer, count: count)
    }
  }

  private static func note(_ request: URLRequest, _ status: Int) {
    let parts = (request.value(forHTTPHeaderField: "Authorization") ?? "").split(separator: " ")
    let auth = parts.count == 2 ? "\(parts[0]):\(parts[1].count)" : "none"
    let line =
      "C113|HTTP|\(request.url?.path ?? "")|status=\(status)"
      + "|appId=\(request.value(forHTTPHeaderField: "X-Intempt-App-Id") ?? "none")|auth=\(auth)\n"
    let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("c113-http.txt")
    lock.lock()
    defer { lock.unlock() }
    if let handle = try? FileHandle(forWritingTo: file) {
      handle.seekToEndOfFile()
      handle.write(Data(line.utf8))
      try? handle.close()
    } else {
      try? Data(line.utf8).write(to: file)
    }
  }
}
"""


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: c113-request-log.py <ios dir>")
    delegates = list(Path(sys.argv[1]).glob("*/AppDelegate.swift"))
    if len(delegates) != 1:
        sys.exit(f"expected one AppDelegate.swift, found {len(delegates)}")
    source = delegates[0].read_text()
    patched, count = re.subn(
        r"(didFinishLaunchingWithOptions[\s\S]*?->\s*Bool\s*\{)",
        lambda m: m.group(1) + "\n    " + REGISTER,
        source,
        count=1,
    )
    if count != 1:
        sys.exit("didFinishLaunchingWithOptions not found in AppDelegate.swift")
    delegates[0].write_text(patched + SWIFT)
    print(f"request log added to {delegates[0]}")


if __name__ == "__main__":
    main()
