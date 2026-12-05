module AddressBook.Domain.Validation
  ( ValidationError (..)
  , validateContactData
  , validateEmail
  , validatePhone
  ) where

import Data.Text (Text)
import Data.Text qualified as T

import AddressBook.Domain.Contact (Contact (..))

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)

data ValidationError = EmptyName | InvalidEmail | InvalidPhone
  deriving (Eq, Show)

validateEmail :: Maybe Text -> Bool
validateEmail = maybe True (any validEmail . T.splitOn "\n")

validEmail :: Text -> Bool
validEmail email =
  case T.splitOn "@" email of
    [local, domain] ->
      not (T.null local)
        && T.all (\character -> isAsciiLetter character || isDigit character || character `elem` ("._%+-" :: String)) local
        && validDomain domain
    _ -> False

validDomain :: Text -> Bool
validDomain domain =
  let (prefixWithDot, suffix) = T.breakOnEnd "." domain
      prefix = T.dropEnd 1 prefixWithDot
   in not (T.null prefix)
        && T.all (\character -> isAsciiLetter character || isDigit character || character `elem` (".-" :: String)) prefix
        && T.length suffix >= 2
        && T.all isAsciiLetter suffix

isAsciiLetter :: Char -> Bool
isAsciiLetter character = isAsciiLower character || isAsciiUpper character

validatePhone :: Maybe Text -> Bool
validatePhone = maybe True (any validPhone . T.splitOn "\n")

validPhone :: Text -> Bool
validPhone phone =
  not (T.null phone)
    && T.all (\character -> isDigit character || character `elem` (" ()+-" :: String)) phone

validateContactData :: Contact -> Either [ValidationError] Contact
validateContactData contact =
  case collectErrors contact of
    []     -> Right contact
    errors -> Left errors
  where
    collectErrors :: Contact -> [ValidationError]
    collectErrors c = nameErrors c ++ emailErrors c ++ phoneErrors c

    nameErrors :: Contact -> [ValidationError]
    nameErrors c
      | T.null (T.strip (contactName c)) = [EmptyName]
      | otherwise = []

    emailErrors :: Contact -> [ValidationError]
    emailErrors c
      | validateEmail (contactEmail c) = []
      | otherwise = [InvalidEmail]

    phoneErrors :: Contact -> [ValidationError]
    phoneErrors c
      | validatePhone (contactPhone c) = []
      | otherwise = [InvalidPhone]
