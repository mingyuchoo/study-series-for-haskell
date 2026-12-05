module Blog.Email.Acs
  ( AcsConfig (..)
  , acsEmailSender
  , parseAcsConnectionString
  ) where

import Control.Exception (SomeException, try)
import Crypto.Hash (Digest, hash)
import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac)
import Data.ByteArray.Encoding (Base (Base64), convertFromBase, convertToBase)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BS8
import Data.ByteString.Lazy.Char8 qualified as LBS8
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (getCurrentTime)
import Data.Time.Format (defaultTimeLocale, formatTime)
import Network.HTTP.Client
  ( Manager
  , RequestBody (RequestBodyBS)
  , httpLbs
  , method
  , parseRequest
  , path
  , queryString
  , requestBody
  , requestHeaders
  , responseBody
  , responseStatus
  )
import Network.HTTP.Types.Status (statusCode)
import System.IO (hPutStrLn, stderr)

import Blog.Email (Code (..), EmailSender (..))

data AcsConfig = AcsConfig
  { acsHost   :: ByteString
  , acsKey    :: ByteString
  , acsSender :: Text
  }

apiPath :: ByteString
apiPath = "/emails:send"

apiQuery :: ByteString
apiQuery = "api-version=2023-03-31"

parseAcsConnectionString :: Text -> Text -> Either String AcsConfig
parseAcsConnectionString conn sender =
  case (lookup "endpoint" kvs, lookup "accesskey" kvs) of
    (Just ep, Just ak) -> do
      keyBytes <- convertFromBase Base64 (encodeUtf8 (T.strip ak))
      let epClean = T.dropWhileEnd (== '/') (T.strip ep)
          hostT = T.dropWhileEnd (== '/') (stripScheme epClean)
      Right
        AcsConfig
          { acsHost = encodeUtf8 hostT
          , acsKey = keyBytes
          , acsSender = sender
          }
    _ -> Left "ACS 연결 문자열에 endpoint/accesskey 가 없습니다."
  where
    kvs =
      [ (T.toLower (T.strip k), T.drop 1 v)
      | seg <- T.splitOn ";" conn
      , let (k, v) = T.breakOn "=" seg
      , not (T.null v)
      ]
    stripScheme t = fromMaybe t (T.stripPrefix "https://" t)

acsEmailSender :: Manager -> AcsConfig -> EmailSender
acsEmailSender mgr cfg = EmailSender $ \email (Code code) -> do
  let subject = "회원가입 인증 코드"
      plain =
        "인증 코드: "
          <> code
          <> "\n\n10분 안에 입력해 주세요. 본인이 요청하지 않았다면 이 메일을 무시하세요."
      bodyBs = encodeUtf8 (renderBody (acsSender cfg) email subject plain)
      contentHash = convertToBase Base64 (hash bodyBs :: Digest SHA256) :: ByteString
  now <- getCurrentTime
  let dateBs = BS8.pack (formatTime defaultTimeLocale "%a, %d %b %Y %H:%M:%S GMT" now)
      stringToSign =
        BS8.intercalate
          "\n"
          [ "POST"
          , apiPath <> "?" <> apiQuery
          , BS8.intercalate ";" [dateBs, acsHost cfg, contentHash]
          ]
      signature = convertToBase Base64 (hmac (acsKey cfg) stringToSign :: HMAC SHA256) :: ByteString
      authHdr =
        "HMAC-SHA256 SignedHeaders=x-ms-date;host;x-ms-content-sha256&Signature=" <> signature
  result <- try $ do
    base <- parseRequest ("https://" <> BS8.unpack (acsHost cfg))
    let req =
          base
            { method = "POST"
            , path = apiPath
            , queryString = "?" <> apiQuery
            , requestHeaders =
                [ ("Content-Type", "application/json")
                , ("x-ms-date", dateBs)
                , ("x-ms-content-sha256", contentHash)
                , ("Authorization", authHdr)
                ]
            , requestBody = RequestBodyBS bodyBs
            }
    httpLbs req mgr
  case result of
    Left (e :: SomeException) ->
      hPutStrLn stderr ("[email] ACS 전송 예외: " <> show e)
    Right resp ->
      let sc = statusCode (responseStatus resp)
       in case sc >= 200 && sc < 300 of
            True -> pure ()
            False ->
              hPutStrLn
                stderr
                ("[email] ACS 전송 실패 status=" <> show sc <> " body=" <> LBS8.unpack (responseBody resp))

renderBody :: Text -> Text -> Text -> Text -> Text
renderBody sender to subject plain =
  T.concat
    [ "{\"senderAddress\":"
    , jsonStr sender
    , ",\"content\":{\"subject\":"
    , jsonStr subject
    , ",\"plainText\":"
    , jsonStr plain
    , "}"
    , ",\"recipients\":{\"to\":[{\"address\":"
    , jsonStr to
    , "}]}}"
    ]

jsonStr :: Text -> Text
jsonStr t = "\"" <> T.concatMap esc t <> "\""
  where
    esc '"'  = "\\\""
    esc '\\' = "\\\\"
    esc '\n' = "\\n"
    esc '\r' = "\\r"
    esc '\t' = "\\t"
    esc c    = T.singleton c
