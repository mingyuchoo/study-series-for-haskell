module Main (
  main,
) where

import Options.Applicative (execParser)
import System.IO (hSetEncoding, stderr, stdin, stdout, utf8)
import Todo.Cli.Options (optionsParserInfo)
import Todo.Cli.Run (runCli)

main :: IO ()
main = do
  hSetEncoding stdin utf8
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  execParser optionsParserInfo >>= runCli
