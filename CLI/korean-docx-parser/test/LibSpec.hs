{-# LANGUAGE OverloadedStrings #-}

module LibSpec
    ( spec
    ) where

import qualified Data.Text        as T

import           Lib

import           System.Directory (doesFileExist, removeFile)

import           Test.Hspec

import           Text.XML

spec :: Spec
spec = do
    describe "parseDocxToMarkdown" $ do
        it "converts DOCX file to Markdown" $ do
            let inputFile = "input/애국가.docx"
                outputFile = "test-output.md"

            inputExists <- doesFileExist inputFile
            inputExists `shouldBe` True

            parseDocxToMarkdown inputFile outputFile

            outputExists <- doesFileExist outputFile
            outputExists `shouldBe` True

            removeFile outputFile

    describe "XML parsing functions" $ do
        it "extracts text from simple paragraph" $ do
            let xmlDoc = createSimpleDoc "테스트 텍스트"
                result = extractTextToMarkdown xmlDoc
            result `shouldSatisfy` T.isInfixOf "테스트 텍스트"

        it "handles empty paragraphs" $ do
            let xmlDoc = createSimpleDoc ""
                result = extractTextToMarkdown xmlDoc
            T.strip result `shouldBe` ""

    describe "getHeadingLevel" $ do
        it "detects Heading1 style" $ do
            getHeadingLevel "Heading1" `shouldBe` Just 1

        it "detects heading 2 style" $ do
            getHeadingLevel "heading 2" `shouldBe` Just 2

        it "detects Heading3 style" $ do
            getHeadingLevel "Heading3" `shouldBe` Just 3

        it "returns Nothing for normal text" $ do
            getHeadingLevel "Normal" `shouldBe` Nothing

        it "returns Nothing for empty style" $ do
            getHeadingLevel "" `shouldBe` Nothing

createSimpleDoc :: T.Text -> Document
createSimpleDoc text =
    let wNs = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        wName' name = Name name (Just wNs) (Just "w")

        textNode = NodeElement $ Element (wName' "t") mempty [NodeContent text]
        runNode = NodeElement $ Element (wName' "r") mempty [textNode]
        paraNode = NodeElement $ Element (wName' "p") mempty [runNode]
        bodyNode = NodeElement $ Element (wName' "body") mempty [paraNode]
        docNode = Element (wName' "document") mempty [bodyNode]
    in Document (Prologue [] Nothing []) docNode []
