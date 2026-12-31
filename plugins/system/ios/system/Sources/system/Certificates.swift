import CryptoKit
import Flutter
import SafariServices
import Security
import UIKit

/// The system's half of `IosMitmTrustStore` in `lib/common/mitm_trust_guided.dart`.
@MainActor
final class Certificates: NSObject, IosCertificatesApi {
  private let registrar: FlutterPluginRegistrar
  private var pageClosed: CheckedContinuation<Void, Never>?

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
  }

  func trustedRoot(chain: [FlutterStandardTypedData], host: String) async -> String? {
    let certificates = chain.map(\.data)
    return await Task.detached { Self.trustedRoot(of: certificates, host: host) }.value
  }

  func showPage(url: String) async {
    guard let url = URL(string: url), let host = registrar.viewController, pageClosed == nil else {
      return
    }
    let page = SFSafariViewController(url: url)
    page.modalPresentationStyle = .pageSheet
    page.delegate = self
    page.presentationController?.delegate = self
    await withCheckedContinuation { closed in
      pageClosed = closed
      host.present(page, animated: true)
    }
  }

  func openSettings() async {
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      return
    }
    await UIApplication.shared.open(url)
  }

  private func answerPageClosed() {
    pageClosed?.resume()
    pageClosed = nil
  }

  nonisolated private static func trustedRoot(of chain: [Data], host: String) -> String? {
    let certificates = chain.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
    let policy = SecPolicyCreateSSL(true, host as CFString)
    var trust: SecTrust?
    guard certificates.count == chain.count,
      SecTrustCreateWithCertificates(certificates as CFArray, policy, &trust) == errSecSuccess,
      let trust
    else {
      return nil
    }
    SecTrustSetNetworkFetchAllowed(trust, false)
    guard SecTrustEvaluateWithError(trust, nil),
      let root = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.last
    else {
      return nil
    }
    // In the form the Core writes a fingerprint in.
    return SHA256.hash(data: SecCertificateCopyData(root) as Data)
      .map { String(format: "%02X", $0) }
      .joined(separator: ":")
  }
}

/// Done tells the first, a swipe down the second.
extension Certificates: @preconcurrency SFSafariViewControllerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
    answerPageClosed()
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    answerPageClosed()
  }
}
