module Main
  ( main
  ) where

import Bootstrap (runServer)

import System.IO (BufferMode (NoBuffering), hSetBuffering, stdout)

main :: IO ()
main = do
  hSetBuffering stdout NoBuffering
  runServer
