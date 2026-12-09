module Main (
  main,
) where

import System.IO (hSetEncoding, stderr, stdout, utf8)
import Test.Hspec (hspec)
import Todo.Store.RegressionSpec qualified
import Todo.Store.SqliteSpec qualified

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  hspec $ do
    Todo.Store.SqliteSpec.spec
    Todo.Store.RegressionSpec.spec
