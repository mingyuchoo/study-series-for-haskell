module Main
    ( main
    ) where

import           Lib

import           System.IO (BufferMode (NoBuffering), hSetBuffering, stdout)

main :: IO ()
main = do
  hSetBuffering stdout NoBuffering

  someFunc filePath
  where
    filePath :: FilePath
    filePath = "data.csv"
