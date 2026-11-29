module Main
  ( main
  ) where

import Test.Hspec (hspec)
import Todo.Cli.OptionsSpec qualified
import Todo.Cli.RenderSpec qualified

main :: IO ()
main = hspec $ do
  Todo.Cli.OptionsSpec.spec
  Todo.Cli.RenderSpec.spec
