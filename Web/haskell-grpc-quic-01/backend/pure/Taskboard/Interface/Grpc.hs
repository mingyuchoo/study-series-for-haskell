-- | gRPC와 gRPC-Web의 바이트 표현: 상태 코드, 메시지 프레임, 트레일러.
module Taskboard.Interface.Grpc (
    Code (..),
    Status (..),
    ok,
    codeNumber,
    codeFromNumber,
    statusHeaders,
    statusFromHeaders,
    frame,
    trailerFrame,
    Frame (..),
    unframe,
    frameSize,
    singleMessage,
    encodeBase64,
    decodeBase64Chunks,
    parseTimeout,
) where

import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Char8 qualified as BC
import Data.CaseInsensitive qualified as CI
import Data.Text (Text)
import Data.Text.Encoding (decodeUtf8Lenient, encodeUtf8)
import Data.Word (Word8)
import Network.HTTP.Types (Header)
import Network.HTTP.Types.URI (urlDecode)
import Numeric (showHex)

-- | gRPC 표준 상태 코드. 선언 순서가 번호입니다.
data Code
    = Ok
    | Cancelled
    | Unknown
    | InvalidArgument
    | DeadlineExceeded
    | NotFound
    | AlreadyExists
    | PermissionDenied
    | ResourceExhausted
    | FailedPrecondition
    | Aborted
    | OutOfRange
    | Unimplemented
    | Internal
    | Unavailable
    | DataLoss
    | Unauthenticated
    deriving stock (Eq, Show, Enum, Bounded)

data Status = Status {code :: !Code, message :: !Text}
    deriving stock (Eq, Show)

ok :: Status
ok = Status Ok ""

codeNumber :: Code -> Int
codeNumber = fromEnum

codeFromNumber :: Int -> Code
codeFromNumber n
    | n >= 0 && n <= fromEnum (maxBound :: Code) = toEnum n
    | otherwise = Unknown

statusHeaders :: Status -> [Header]
statusHeaders status =
    ("grpc-status", BC.pack (show (codeNumber status.code)))
        : [("grpc-message", percentEncode (encodeUtf8 status.message)) | status.message /= ""]

statusFromHeaders :: [Header] -> Maybe Status
statusFromHeaders headers = do
    (number, "") <- BC.readInt =<< lookup "grpc-status" headers
    let message = maybe "" (decodeUtf8Lenient . urlDecode False) (lookup "grpc-message" headers)
    pure (Status (codeFromNumber number) message)

-- | gRPC 명세의 Percent-Encoded: 0x20-0x7E 가운데 @%@를 뺀 나머지만 그대로 둡니다.
percentEncode :: ByteString -> ByteString
percentEncode = B.concatMap escape
  where
    escape :: Word8 -> ByteString
    escape byte
        | byte >= 0x20 && byte <= 0x7E && byte /= 0x25 = B.singleton byte
        | byte < 0x10 = "%0" <> hex byte
        | otherwise = "%" <> hex byte
    hex byte = BC.map upper (BC.pack (showHex byte ""))
    upper c = if c >= 'a' && c <= 'f' then toEnum (fromEnum c - 32) else c

-- | 압축하지 않은 메시지 프레임.
frame :: ByteString -> ByteString
frame = framed 0

-- | gRPC-Web은 HTTP 트레일러 대신 본문의 마지막 프레임(0x80)에 상태를 담습니다.
trailerFrame :: Status -> ByteString
trailerFrame status =
    framed 0x80 (B.concat [CI.foldedCase key <> ": " <> value <> "\r\n" | (key, value) <- statusHeaders status])

framed :: Word8 -> ByteString -> ByteString
framed flag body = B.pack (flag : [fromIntegral (size `shiftR` n) .&. 0xFF | n <- [24, 16, 8, 0]]) <> body
  where
    size = B.length body

data Frame = Frame {flag :: !Word8, body :: !ByteString}
    deriving stock (Eq, Show)

-- | 온전한 프레임들과, 아직 덜 도착한 나머지 바이트.
unframe :: ByteString -> ([Frame], ByteString)
unframe input
    | B.length input < total = ([], input)
    | otherwise = let (more, left) = unframe rest in (Frame (B.head whole) (B.drop 5 whole) : more, left)
  where
    total = frameSize input
    (whole, rest) = B.splitAt total input

-- | 첫 프레임을 풀려면 필요한 전체 바이트 수. 머리말이 덜 왔으면 우선 머리말의 크기입니다.
frameSize :: ByteString -> Int
frameSize input
    | B.length input < 5 = 5
    | otherwise = 5 + B.foldl' (\n byte -> n `shiftL` 8 .|. fromIntegral byte) 0 (B.take 4 (B.drop 1 input))

-- | 이 서비스의 요청은 모두 메시지 하나입니다.
singleMessage :: ByteString -> Either Status ByteString
singleMessage input = case unframe input of
    ([Frame 0 message], "") -> Right message
    ([Frame 1 _], "") -> Left (Status Unimplemented "압축된 메시지는 지원하지 않습니다")
    _ -> Left (Status Internal "gRPC 메시지 프레임이 올바르지 않습니다")

encodeBase64 :: ByteString -> ByteString
encodeBase64 = Base64.encode

-- | gRPC-Web-Text 본문. 따로 인코딩한 base64 조각이 이어져 있을 수 있어 4글자씩 풉니다.
decodeBase64Chunks :: ByteString -> Maybe ByteString
decodeBase64Chunks = fmap B.concat . traverse decode . quads
  where
    decode = either (const Nothing) Just . Base64.decode
    quads input
        | B.null input = []
        | otherwise = let (quad, rest) = B.splitAt 4 input in quad : quads rest

-- | @grpc-timeout@ 헤더를 마이크로초로 바꿉니다.
parseTimeout :: ByteString -> Maybe Int
parseTimeout raw = do
    (amount, unit) <- BC.readInt raw
    if amount < 0 || B.length raw > 9
        then Nothing
        else case unit of
            "H" -> Just (amount * 3_600_000_000)
            "M" -> Just (amount * 60_000_000)
            "S" -> Just (amount * 1_000_000)
            "m" -> Just (amount * 1_000)
            "u" -> Just amount
            "n" -> Just (amount `div` 1_000)
            _ -> Nothing
