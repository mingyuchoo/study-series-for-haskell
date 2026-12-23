{-| 리스너들이 공유하는 TLS 설정. 다른 CA의 클라이언트 인증서는 어느 포트에서든
핸드셰이크에서 거절합니다.
-}
module Taskboard.Server.Tls (
    ClientCertificate (..),
    TlsMaterial (..),
    loadTlsMaterial,
    serverHooks,
    tcpParams,
) where

import Control.Exception (throwIO)
import Data.X509 qualified as X509
import Data.X509.CertificateStore (CertificateStore, listCertificates, readCertificateStore)
import Data.X509.Validation qualified as X509
import Network.TLS qualified as Tls
import Taskboard.Server.Config (Config (..))

data ClientCertificate
    = -- | 요청하지 않습니다. 브라우저에 인증서 선택 창이 뜨지 않습니다.
      Ignored
    | -- | 내면 검증하고, 없으면 세션 쿠키로 인증합니다.
      Optional
    | Required
    deriving stock (Eq, Show)

data TlsMaterial = TlsMaterial
    { ca :: CertificateStore
    , credential :: Tls.Credential
    }

loadTlsMaterial :: Config -> IO TlsMaterial
loadTlsMaterial config = do
    ca <- readCertificateStore config.caCert >>= maybe (missing config.caCert) pure
    credential <- Tls.credentialLoadX509 config.serverCert config.serverKey >>= either (const (missing config.serverCert)) pure
    pure TlsMaterial{..}
  where
    missing path = throwIO (userError (path <> " 를 읽을 수 없습니다. 먼저 scripts/gen-certs.sh 를 실행하세요"))

-- | 클라이언트 인증서 검증. QUIC과 TCP가 같은 규칙을 씁니다.
serverHooks :: ClientCertificate -> TlsMaterial -> Tls.ServerHooks
serverHooks policy material = Tls.defaultServerHooks{Tls.onClientCertificate = verify}
  where
    verify chain@(X509.CertificateChain certificates)
        | null certificates =
            pure $
                if policy == Required
                    then Tls.CertificateUsageReject Tls.CertificateRejectAbsent
                    else Tls.CertificateUsageAccept
        | otherwise = do
            problems <- X509.validate X509.HashSHA256 X509.defaultHooks checks material.ca X509.defaultValidationCache ("", "") chain
            pure $ case problems of
                [] -> Tls.CertificateUsageAccept
                _
                    | X509.UnknownCA `elem` problems -> reject Tls.CertificateRejectUnknownCA
                    | X509.Expired `elem` problems -> reject Tls.CertificateRejectExpired
                    | otherwise -> reject (Tls.CertificateRejectOther (show problems))
    reject = Tls.CertificateUsageReject
    checks =
        X509.defaultChecks
            { X509.checkFQHN = False -- 클라이언트 인증서의 이름은 호스트가 아니라 사용자입니다.
            , X509.checkLeafKeyPurpose = [X509.KeyUsagePurpose_ClientAuth]
            }

-- | TCP 리스너용. ALPN은 h2만 제공합니다.
tcpParams :: ClientCertificate -> TlsMaterial -> Tls.ServerParams
tcpParams policy material =
    Tls.defaultParamsServer
        { Tls.serverWantClientCert = policy /= Ignored
        , Tls.serverCACertificates = listCertificates material.ca
        , Tls.serverShared = Tls.defaultShared{Tls.sharedCredentials = Tls.Credentials [material.credential]}
        , Tls.serverHooks =
            (serverHooks policy material)
                { Tls.onALPNClientSuggest = Just (\offered -> pure (if "h2" `elem` offered then "h2" else ""))
                }
        }
