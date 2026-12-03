module Fixture
  ( line
  , parse
  ) where

import Data.Aeson (Value)
import Data.Aeson qualified as Aeson
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import GHC.Stack (HasCallStack)

line :: Text -> ByteString
line = encodeUtf8 . Text.replace "'" "\""

parse :: (HasCallStack) => Text -> Value
parse = either error id . Aeson.eitherDecodeStrict . line
