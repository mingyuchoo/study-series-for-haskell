module Main (
  main,
) where

import System.IO (hSetEncoding, stderr, stdout, utf8)
import Test.Hspec (hspec)
import Todo.Cli.OptionsSpec qualified
import Todo.Cli.RenderSpec qualified

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  hspec $ do
    Todo.Cli.OptionsSpec.spec
    Todo.Cli.RenderSpec.spec
