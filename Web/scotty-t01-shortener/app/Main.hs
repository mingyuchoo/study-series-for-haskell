module Main
  ( main
  ) where

import Lib (shortener)

import System.IO (BufferMode (NoBuffering), hSetBuffering, stdout)

main :: IO ()
main = do
  hSetBuffering stdout NoBuffering
  shortener
