-- | 모든 리스너가 공유하는 재료.
module Taskboard.Server.Site (Site (..), newSite, assetHeaders, identify) where

import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BC
import Data.Text (Text)
import Network.HTTP.Types (Header)
import Network.Socket (PortNumber)
import Taskboard.Application.Sessions (Sessions, findActive)
import Taskboard.Domain (Session (..), sessionId)
import Taskboard.Interface.Identity (Caller (..), Transport)
import Taskboard.Interface.Routing qualified as Routing
import Taskboard.Interface.SessionCookie qualified as SessionCookie
import Taskboard.Server.Assets (Assets)
import Taskboard.Server.Log (Logger)
import Taskboard.Server.Service (Service)

data Site = Site
    { service :: Service
    , assets :: Assets
    , sessions :: Sessions
    , logger :: Logger
    , uiUrl :: ByteString
    -- ^ 로그인 뒤 돌아올 화면.
    , loginUrl :: ByteString
    -- ^ mTLS를 요구하는 로그인 주소.
    , loginOrigin :: ByteString
    }

newSite :: Service -> Assets -> Sessions -> Logger -> String -> PortNumber -> PortNumber -> Site
newSite service assets sessions logger host uiPort mtlsPort =
    Site
        { uiUrl = origin uiPort <> "/"
        , loginUrl = loginOrigin <> Routing.loginPath
        , ..
        }
  where
    origin port = "https://" <> BC.pack host <> ":" <> BC.pack (show port)
    loginOrigin = origin mtlsPort

assetHeaders :: Site -> [Header]
assetHeaders site =
    [ ("content-security-policy", Routing.contentSecurityPolicy site.loginOrigin)
    , ("x-content-type-options", "nosniff")
    , ("cache-control", "no-cache")
    ]

-- | 인증서가 있으면 인증서로, 없으면 세션 쿠키로 호출자를 확인합니다.
identify :: Site -> Maybe Text -> [ByteString] -> Transport -> IO (Maybe Caller)
identify site certificate cookies transport = case (certificate, SessionCookie.fromHeaders cookies) of
    (Just commonName, _) -> pure (Just Caller{commonName, transport, session = Nothing})
    (Nothing, Nothing) -> pure Nothing
    (Nothing, Just token) -> do
        let key = sessionId token
        found <- findActive site.sessions key
        pure ((\session -> Caller{commonName = session.commonName, transport, session = Just key}) <$> found)
