module Protocol.JsonLine
  ( maxBytes
  , isBlank
  , decode
  , encode
  ) where

import Data.Aeson (Value (Object))
import Data.Aeson qualified as Aeson
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as LazyByteString
import Kernel.Error (Error)
import Kernel.Error qualified as Error

maxBytes :: Int
maxBytes = 16 * 1024 * 1024

isBlank :: ByteString -> Bool
isBlank = Char8.all (`elem` [' ', '\t', '\n', '\r', '\f'])

parse :: ByteString -> Either Error Value
parse line = case Aeson.decodeStrict line of
  Just message@(Object _) -> Right message
  Just _ -> Error.violation "native runtime returned a non-object message"
  Nothing -> Error.violation "native runtime returned invalid JSON"

decode :: ByteString -> Either Error Value
decode line
  | ByteString.length line > maxBytes = Error.violation "native runtime line exceeds 16 MiB"
  | otherwise = parse line

encode :: Value -> ByteString
encode message = LazyByteString.toStrict (Aeson.encode message) <> "\n"
