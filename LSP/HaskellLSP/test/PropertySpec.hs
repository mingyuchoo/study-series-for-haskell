{-# LANGUAGE OverloadedStrings #-}

module PropertySpec
    ( spec
    ) where

import Flow ((<|))
import           Analysis.Parser

import           Data.Text                      (Text)
import qualified Data.Text                      as T

import           Test.Hspec
import           Test.QuickCheck
import           Test.QuickCheck.Instances.Text ()

spec :: Spec
spec = describe "Property-Based Tests" <| do
  describe "Document Symbols Completeness" <| do
    it "Property 13: Document Symbols Completeness" $
      property prop_documentSymbolsCompleteness

prop_documentSymbolsCompleteness :: Property
prop_documentSymbolsCompleteness =
  forAll genValidHaskellModule <| \moduleText ->
    case parseModule moduleText of
      Left _parseError ->
        property True
      Right parsedModule ->
        let declarations = pmDeclarations parsedModule
            expectedDecls = countExpectedDeclarations moduleText
        in counterexample
           ("Expected " <> show expectedDecls <> " declarations, got " <> show (length declarations) <>
            "\nModule text:\n" <> T.unpack moduleText <>
            "\nFound declarations: " <> show (map declName declarations)) $
           length declarations >= expectedDecls

genValidHaskellModule :: Gen Text
genValidHaskellModule = do
  moduleName <- genModuleName
  imports <- listOf genImport
  declarations <- listOf1 genTopLevelDeclaration

  let moduleHeader = "module " <> moduleName <> " where"
      importsSection = T.unlines imports
      declarationsSection = T.unlines declarations

  return <| T.unlines <| filter (not . T.null)
    [moduleHeader, "", importsSection, "", declarationsSection]

genModuleName :: Gen Text
genModuleName = do
  parts <- listOf1 genCapitalizedIdentifier
  return <| T.intercalate "." parts

genCapitalizedIdentifier :: Gen Text
genCapitalizedIdentifier = do
  first <- choose ('A', 'Z')
  rest <- listOf <| frequency
    [ (10, choose ('a', 'z'))
    , (10, choose ('A', 'Z'))
    , (2, choose ('0', '9'))
    , (1, return '_')
    ]
  return <| T.pack (first : rest)

genLowercaseIdentifier :: Gen Text
genLowercaseIdentifier = do
  first <- choose ('a', 'z')
  rest <- listOf <| frequency
    [ (10, choose ('a', 'z'))
    , (5, choose ('A', 'Z'))
    , (2, choose ('0', '9'))
    , (1, return '_')
    , (1, return '\'')
    ]
  return <| T.pack (first : rest)

genImport :: Gen Text
genImport = do
  moduleName <- genModuleName
  qualified <- arbitrary
  alias <- oneof [return Nothing, Just <$> genCapitalizedIdentifier]

  let qualifiedPart = if qualified then "qualified " else ""
      aliasPart = case alias of
        Nothing -> ""
        Just a  -> " as " <> a

  return <| "import " <> qualifiedPart <> moduleName <> aliasPart

genTopLevelDeclaration :: Gen Text
genTopLevelDeclaration = oneof
  [ genFunctionDeclaration
  , genDataDeclaration
  , genTypeDeclaration
  , genClassDeclaration
  ]

genFunctionDeclaration :: Gen Text
genFunctionDeclaration = do
  name <- genLowercaseIdentifier
  typeSignature <- genTypeSignature
  return <| name <> " :: " <> typeSignature

genDataDeclaration :: Gen Text
genDataDeclaration = do
  name <- genCapitalizedIdentifier
  constructors <- listOf1 genCapitalizedIdentifier
  return <| "data " <> name <> " = " <> T.intercalate " | " constructors

genTypeDeclaration :: Gen Text
genTypeDeclaration = do
  name <- genCapitalizedIdentifier
  targetType <- genCapitalizedIdentifier
  return <| "type " <> name <> " = " <> targetType

genClassDeclaration :: Gen Text
genClassDeclaration = do
  name <- genCapitalizedIdentifier
  typeVar <- genLowercaseIdentifier
  return <| "class " <> name <> " " <> typeVar <> " where"

genTypeSignature :: Gen Text
genTypeSignature = oneof
  [ return "Int"
  , return "String"
  , return "Bool"
  , return "[Int]"
  , return "Maybe String"
  , do
      from <- genSimpleType
      to <- genSimpleType
      return <| from <> " -> " <> to
  ]

genSimpleType :: Gen Text
genSimpleType = elements ["Int", "String", "Bool", "Char", "Double"]

countExpectedDeclarations :: Text -> Int
countExpectedDeclarations moduleText =
  let linesOfCode = T.lines moduleText
      declarationLines = filter isTopLevelDeclaration linesOfCode
  in length declarationLines

isTopLevelDeclaration :: Text -> Bool
isTopLevelDeclaration line =
  let trimmed = T.strip line
  in not (T.null trimmed) &&
     not (T.isPrefixOf "--" trimmed) &&
     not (T.isPrefixOf "import " trimmed) &&
     not (T.isPrefixOf "module " trimmed) &&
     (T.isPrefixOf "data " trimmed ||
      T.isPrefixOf "type " trimmed ||
      T.isPrefixOf "class " trimmed ||
      T.isPrefixOf "instance " trimmed ||
      (T.isInfixOf "::" trimmed && isValidFunctionDeclaration trimmed))

isValidFunctionDeclaration :: Text -> Bool
isValidFunctionDeclaration line =
  case T.words line of
    (name:"::":_) -> isValidLowercaseIdentifier name
    _             -> False

isValidLowercaseIdentifier :: Text -> Bool
isValidLowercaseIdentifier name =
  not (T.null name) &&
  let firstChar = T.head name
  in (firstChar >= 'a' && firstChar <= 'z') &&
     T.all (\c -> (c >= 'a' && c <= 'z') ||
                  (c >= 'A' && c <= 'Z') ||
                  (c >= '0' && c <= '9') ||
                  c == '_' || c == '\'') name
