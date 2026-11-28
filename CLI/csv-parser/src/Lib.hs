{-# LANGUAGE OverloadedStrings #-}

module Lib
    ( someFunc
    ) where

import           Control.Exception    (IOException, tryJust)
import           Control.Monad        (unless)

import qualified Data.ByteString.Lazy as B
import           Data.Csv
import           Data.Kind            (Type)
import qualified Data.Vector          as V

import           System.Directory     (doesFileExist)
import           System.IO.Error

type Person :: Type
data Person = Person { name :: String
                     , age  :: Int
                     , city :: String
                     }
     deriving (Show)

instance FromNamedRecord Person where
  parseNamedRecord m =
    Person
      <$> m .: "name"
      <*> m .: "age"
      <*> m .: "city"

createCSVFileIfNotExist :: FilePath -> IO ()
createCSVFileIfNotExist filePath = do
  exists <- doesFileExist filePath
  unless exists $ do
    putStrLn $ "Creating example CSV file: " ++ filePath
    B.writeFile filePath exampleCSVContent
  where
    exampleCSVContent :: B.ByteString
    exampleCSVContent = "name,age,city\nAlice,30,New York\nBob,25,London\nCharlie,40,Paris\n"

loadAndParseCSV :: FilePath -> IO (Either String [Person])
loadAndParseCSV filePath = do
  result <- tryJust (\e -> if isDoesNotExistError e then Just e else Nothing) (B.readFile filePath) :: IO (Either IOException B.ByteString)
  case result of
    Left err -> return $ Left $ show err
    Right csvData -> case decodeByName csvData of
      Left err           -> return $ Left err
      Right (_, records) -> return $ Right (V.toList records)

someFunc :: FilePath -> IO ()
someFunc filePath = do
  createCSVFileIfNotExist filePath

  result <- loadAndParseCSV filePath

  case result of
    Left err -> putStrLn $ "Error decoding CSV file: " ++ err
    Right records -> do
      putStrLn "Parsed Records:"
      mapM_ print records
