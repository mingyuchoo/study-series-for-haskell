{-| 호출자의 신원. 인증서는 mTLS로 이미 검증된 것만 다룹니다. 서명 검증은 TLS 계층이
끝냅니다.
-}
module Taskboard.Interface.Identity (
    Transport (..),
    transportLabel,
    Caller (..),
    commonName,
) where

import Data.ASN1.Types.String (asn1CharacterToString)
import Data.Text (Text)
import Data.Text qualified as T
import Data.X509 qualified as X509
import Taskboard.Domain.Session (SessionId)

data Transport = GrpcWebOverTcp | GrpcOverHttp2 | GrpcOverHttp3 | GrpcWebOverHttp3
    deriving stock (Eq, Show)

transportLabel :: Transport -> Text
transportLabel = \case
    GrpcWebOverTcp -> "gRPC-Web / TLS / TCP"
    GrpcOverHttp2 -> "gRPC / HTTP/2 / TLS / TCP"
    GrpcOverHttp3 -> "gRPC / HTTP/3 / QUIC / UDP"
    GrpcWebOverHttp3 -> "gRPC-Web / HTTP/3 / QUIC / UDP"

data Caller = Caller
    { commonName :: !Text
    , transport :: !Transport
    , session :: !(Maybe SessionId)
    -- ^ 세션 쿠키로 인증했다면 그 세션. 인증서로 직접 인증했다면 'Nothing'.
    }
    deriving stock (Eq, Show)

-- | 인증서 체인에서 첫 인증서의 Subject CN. 없거나 비어 있으면 'Nothing'.
commonName :: X509.CertificateChain -> Maybe Text
commonName (X509.CertificateChain chain) = case chain of
    [] -> Nothing
    leaf : _ -> do
        raw <- X509.getDnElement X509.DnCommonName (X509.certSubjectDN (X509.getCertificate leaf))
        name <- T.strip . T.pack <$> asn1CharacterToString raw
        if T.null name then Nothing else Just name
