module Protocol.JsonAccess
  ( member
  , path
  , string
  , bool
  , int
  , list
  , items
  , isNull
  , equalsString
  , requiredString
  , withField
  , array
  , number
  , optionalString
  , render
  ) where

import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (parseJSON, parseMaybe)
import Data.ByteString.Lazy qualified as LazyByteString
import Data.Foldable (toList)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8)
import Kernel.Error (Error)
import Kernel.Error qualified as Error

member :: Text -> Value -> Value
member name = \case
  Object fields -> fromMaybe Null (KeyMap.lookup (Key.fromText name) fields)
  _ -> Null

path :: [Text] -> Value -> Value
path names json = foldl' (flip member) json names

string :: Value -> Maybe Text
string = \case
  String value -> Just value
  _ -> Nothing

bool :: Value -> Maybe Bool
bool = \case
  Bool value -> Just value
  _ -> Nothing

int :: Value -> Maybe Int
int = \case
  value@(Number _) -> parseMaybe parseJSON value
  _ -> Nothing

list :: Value -> Maybe [Value]
list = \case
  Array values -> Just (toList values)
  _ -> Nothing

items :: Value -> [Value]
items = fromMaybe [] . list

isNull :: Value -> Bool
isNull = (== Null)

equalsString :: Text -> Value -> Bool
equalsString expected json = string json == Just expected

requiredString :: [Text] -> Value -> Either Error Text
requiredString names json = case string (path names json) of
  Just value | not (Text.null value) -> Right value
  _ ->
    Left
      (Error.ProtocolViolation ("runtime response is missing /" <> Text.intercalate "/" names))

withField :: Text -> Value -> Value -> Value
withField name value = \case
  Object fields -> Object (KeyMap.insert (Key.fromText name) value fields)
  _ -> Object (KeyMap.singleton (Key.fromText name) value)

array :: [Value] -> Value
array = Aeson.toJSON

number :: Int -> Value
number = Number . fromIntegral

optionalString :: Maybe Text -> Value
optionalString = maybe Null String

render :: Value -> Text
render = decodeUtf8 . LazyByteString.toStrict . Aeson.encode
