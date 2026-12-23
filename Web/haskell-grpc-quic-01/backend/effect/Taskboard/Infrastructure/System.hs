-- | 시스템 시계, UUID, 난수.
module Taskboard.Infrastructure.System (systemClock, uuidGenerator, randomTokens, uuidV7) where

import Crypto.Random (getRandomBytes)
import Data.Bits (shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time.Clock.POSIX (getPOSIXTime)
import Taskboard.Application.Ports (Clock, IdGenerator, TokenGenerator)
import Taskboard.Domain (Timestamp (..), parseTaskId, tokenFromRandom)
import Text.Printf (printf)

systemClock :: Clock
systemClock = Timestamp . floor . (* 1000) <$> getPOSIXTime

uuidGenerator :: IdGenerator
uuidGenerator = do
    now <- systemClock
    random <- getRandomBytes 10
    either (fail . show) pure (parseTaskId (uuidV7 now random))

randomTokens :: TokenGenerator
randomTokens = tokenFromRandom <$> getRandomBytes 32

-- | RFC 9562 UUIDv7: 앞 48비트가 시각이라 문자열 순서가 만든 순서와 같습니다. 난수는 10바이트입니다.
uuidV7 :: Timestamp -> ByteString -> Text
uuidV7 (Timestamp millis) random = T.intercalate "-" (split [8, 4, 4, 4, 12] digits)
  where
    time = [fromIntegral (millis `shiftR` n) | n <- [40, 32, 24, 16, 8, 0]]
    tagged = case B.unpack random of
        a : b : c : rest -> (a .&. 0x0F .|. 0x70) : b : (c .&. 0x3F .|. 0x80) : rest
        short -> short
    digits = T.pack (concatMap (printf "%02x") (time <> tagged))
    split [] _ = []
    split (n : ns) text = let (part, rest) = T.splitAt n text in part : split ns rest
