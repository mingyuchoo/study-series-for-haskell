-- | 환경 변수 → 설정. 읽기는 @main@이 하고, 여기서는 주어진 조회 함수만으로 해석합니다.
module Taskboard.Server.Config (Config (..), Address (..), parseConfig, addressText) where

import Data.IP (IP (..))
import Data.List (stripPrefix)
import Data.Maybe (fromMaybe)
import Network.Socket (PortNumber)
import System.FilePath ((</>))
import Taskboard.Server.Log (Level, parseLevel)
import Text.Read (readMaybe)

data Address = Address {ip :: !IP, port :: !PortNumber}
    deriving stock (Eq, Show)

data Config = Config
    { httpsAddress :: Address
    -- ^ TCP에서는 HTTP/2(gRPC-Web + 정적 파일), 같은 번호의 UDP에서는 HTTP/3.
    , mtlsAddress :: Address
    -- ^ 클라이언트 인증서가 필수인 TCP 포트. 브라우저가 로그인하는 곳입니다.
    , publicHost :: String
    -- ^ 브라우저 주소창에 보이는 호스트. 서버 인증서의 이름과 같아야 합니다.
    , grpcAddress :: Address
    -- ^ 네이티브 gRPC (HTTP/2).
    , advertiseHttp3 :: Bool
    -- ^ 브라우저에 @Alt-Svc@로 HTTP/3를 알릴지 여부.
    , database :: FilePath
    , assetsDir :: FilePath
    , caCert :: FilePath
    , serverCert :: FilePath
    , serverKey :: FilePath
    , logLevel :: Level
    }
    deriving stock (Eq, Show)

parseConfig :: (String -> Maybe String) -> Either String Config
parseConfig environment = do
    httpsAddress <- address "HTTPS_ADDR" "127.0.0.1:8443"
    mtlsAddress <- address "MTLS_ADDR" "127.0.0.1:8444"
    grpcAddress <- address "GRPC_ADDR" "127.0.0.1:50051"
    advertiseHttp3 <- case get "ADVERTISE_HTTP3" "true" of
        "true" -> Right True
        "false" -> Right False
        other -> Left ("ADVERTISE_HTTP3=" <> other <> " 는 true 또는 false여야 합니다")
    logLevel <- case get "LOG_LEVEL" "info" of
        raw -> maybe (Left ("LOG_LEVEL=" <> raw <> " 는 debug, info, warn, error 가운데 하나여야 합니다")) Right (parseLevel raw)
    pure
        Config
            { publicHost = get "PUBLIC_HOST" "localhost"
            , database = get "DATABASE_PATH" "../data/taskboard.sqlite"
            , assetsDir = get "ASSETS_DIR" "../frontend/dist"
            , caCert = certs </> "ca.crt"
            , serverCert = certs </> "server.crt"
            , serverKey = certs </> "server.key"
            , ..
            }
  where
    get key fallback = fromMaybe fallback (environment key)
    certs = get "CERT_DIR" "../certs"
    address key fallback =
        let raw = get key fallback
         in maybe (Left (key <> "=" <> raw <> " 는 올바른 주소가 아닙니다 (예: 127.0.0.1:8443)")) Right (parseAddress raw)

-- | @127.0.0.1:8443@ 또는 @[::1]:8443@.
parseAddress :: String -> Maybe Address
parseAddress raw = do
    (host, rawPort) <- case stripPrefix "[" raw of
        Just rest | (host, ']' : ':' : port) <- break (== ']') rest -> Just (host, port)
        Just _ -> Nothing
        Nothing | (host, ':' : port) <- break (== ':') raw -> Just (host, port)
        Nothing -> Nothing
    ip <- readMaybe host
    number <- readMaybe rawPort :: Maybe Int
    if number >= 0 && number <= 65535 then Just (Address ip (fromIntegral number)) else Nothing

addressText :: Address -> String
addressText (Address ip port) = case ip of
    IPv4 v4 -> show v4 <> ":" <> show port
    IPv6 v6 -> "[" <> show v6 <> "]:" <> show port
