
import Lib
import System.Environment (withArgs)
import System.Exit (ExitCode (ExitFailure))
import Test.Hspec

main :: IO ()
main = hspec spec

spec :: Spec
spec = do
    describe "Given Prelude" $ do
        context "when use `read` function" $ do
            it "should parse integers" $ do
                read "10" `shouldBe` (10 :: Int)
            it "should parse floating-point numbers" $ do
                read "2.5" `shouldBe` (2.5 :: Float)
    describe "Given Lib" $ do
        context "when no command is provided" $ do
            it "exits with a failure" $ do
                withArgs [] someFunc `shouldThrow` (== ExitFailure 1)
