module Main
  ( main
  ) where

import Options.Applicative (execParser)
import Todo.Cli.Options (optionsParserInfo)
import Todo.Cli.Run (runCli)

main :: IO ()
main = execParser optionsParserInfo >>= runCli
