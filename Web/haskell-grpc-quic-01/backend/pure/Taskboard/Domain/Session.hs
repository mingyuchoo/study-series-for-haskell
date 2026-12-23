-- | mTLS로 로그인한 브라우저에 주는 짧은 세션의 규칙.
module Taskboard.Domain.Session (
    sessionSeconds,
    SessionToken,
    tokenFromRandom,
    parseToken,
    revealToken,
    SessionId,
    sessionId,
    sessionIdText,
    Session (..),
    openSession,
    isActive,
) where

import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteString (ByteString)
import Data.ByteString.Base16 qualified as Base16
import Data.Char (isDigit)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeLatin1, encodeUtf8)
import Taskboard.Domain.Task (DomainError (..), Timestamp (..))

sessionSeconds :: Int64
sessionSeconds = 15 * 60

-- | 쿠키에 담기는 비밀 값. 저장하거나 기록하지 않습니다.
newtype SessionToken = SessionToken Text
    deriving newtype (Eq)

instance Show SessionToken where
    show _ = "SessionToken(***)"

-- | 32바이트 난수로 만듭니다.
tokenFromRandom :: ByteString -> SessionToken
tokenFromRandom = SessionToken . decodeLatin1 . Base16.encode

parseToken :: Text -> Either DomainError SessionToken
parseToken raw
    | T.length raw == 64 && T.all isLowerHex raw = Right (SessionToken raw)
    | otherwise = Left InvalidSession
  where
    isLowerHex c = isDigit c || (c >= 'a' && c <= 'f')

revealToken :: SessionToken -> Text
revealToken (SessionToken raw) = raw

newtype SessionId = SessionId Text
    deriving newtype (Eq, Show)

-- | 저장용 식별자. DB가 유출되어도 토큰을 되살릴 수 없습니다.
sessionId :: SessionToken -> SessionId
sessionId (SessionToken raw) = SessionId (T.pack (show digest))
  where
    digest = hash (encodeUtf8 raw) :: Digest SHA256

sessionIdText :: SessionId -> Text
sessionIdText (SessionId raw) = raw

data Session = Session
    { commonName :: !Text
    , expiresAt :: !Timestamp
    }
    deriving stock (Eq, Show)

openSession :: Text -> Timestamp -> Session
openSession commonName (Timestamp now) =
    Session{commonName, expiresAt = Timestamp (now + sessionSeconds * 1000)}

isActive :: Session -> Timestamp -> Bool
isActive session now = now < session.expiresAt
