module Blog.Email
  ( Code (..)
  , EmailSender (..)
  , logEmailSender
  , newCode
  ) where

import Crypto.Random (SystemDRG, getSystemDRG, randomBytesGenerate)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import System.IO (hPutStrLn, stderr)
import Text.Printf (printf)

newtype Code = Code { unCode :: Text }
  deriving stock (Eq, Show)

newCode :: IO Code
newCode = do
  drg <- getSystemDRG
  let (bs, _) = randomBytesGenerate 4 drg :: (ByteString, SystemDRG)
      n = BS.foldl' (\acc b -> acc * 256 + fromIntegral b) (0 :: Integer) bs
  pure (Code (T.pack (printf "%06d" (n `mod` 1000000))))

newtype EmailSender = EmailSender { sendCode :: Text -> Code -> IO () }

logEmailSender :: EmailSender
logEmailSender = EmailSender $ \email (Code code) ->
  hPutStrLn stderr (T.unpack ("[email] " <> email <> " 인증코드: " <> code))
