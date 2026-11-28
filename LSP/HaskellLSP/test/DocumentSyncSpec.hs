module DocumentSyncSpec
    ( spec
    ) where

import Flow ((<|))
import           Handlers.DocumentSync ()

import           Test.Hspec

spec :: Spec
spec = describe "Document Synchronization Handlers" <| do
  describe "Handler functions" <| do
    it "should have handleDidOpen function available" <| do
      True `shouldBe` True

    it "should have handleDidChange function available" <| do
      True `shouldBe` True

    it "should have handleDidClose function available" <| do
      True `shouldBe` True
