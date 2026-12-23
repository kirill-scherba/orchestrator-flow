{-# LANGUAGE OverloadedStrings #-}
module Flow.Decode (decodeFlow) where

import Control.Monad (unless)
import qualified Data.Aeson as A
import qualified Data.ByteString.Lazy as B
import Data.Char (isAlphaNum)
import Data.List (nub, sortOn)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Data.Void (Void)
import Flow.Encode (encodeFlow)
import Flow.Parser (parseFlow, quoted)
import Flow.Validate (alias)
import Text.Megaparsec
import Text.Megaparsec.Char (char, space)

-- Ordered objects retain user order and expose duplicate keys before conversion.
data Json = Obj Fields | Arr [Json] | Str Text | Atom Text deriving (Show, Eq)
type Fields = [(Text,Json)]

json :: Parsec Void Text Json
json = choice [obj, Arr <$> items '[' ']' json, Str <$> quoted, atom] <* space
  where
    items :: Char -> Char -> Parsec Void Text a -> Parsec Void Text [a]
    items a b p = between (char a *> space) (char b) (sepBy p (char ',' *> space))
    obj = do
        xs <- items '{' '}' ((,) <$> quoted <* space <* char ':' <* space <*> json)
        unless (length xs == length (nub (map fst xs))) (fail "Duplicate key")
        pure (Obj xs)
    atom = Atom <$> takeWhile1P Nothing (\c -> c > ' ' && not (c == ',' || c == ']' || c == '}'))

readJson :: Text -> Either String Json
readJson input = do
    case A.eitherDecodeStrict' (encodeUtf8 input) :: Either String A.Value of
        Left _ -> Left "Invalid JSON"
        Right _ -> pure ()
    case parse (space *> json <* eof) "-" input of
        Left _ -> Left "Duplicate JSON key or unsupported JSON syntax"
        Right v -> Right v

-- Normalize only the scenario-level false flag. Arrays retain their order.
canonical :: Json -> Json
canonical (Obj root) = sorted (Obj (map section root))
  where
    section ("scenarios",Obj xs) = ("scenarios",Obj (map strip xs))
    section x = x
    strip (k,Obj fs) = (k,Obj (filter (/= ("disable",Atom "false")) fs))
    strip x = x
    sorted (Obj xs) = Obj (sortOn fst [(k,sorted v) | (k,v) <- xs])
    sorted (Arr xs) = Arr (map sorted xs)
    sorted v = v
canonical x = x

-- Never emit partial or lossy source, even for fields this version cannot express.
decodeFlow :: Text -> Either String Text
decodeFlow input = do
    doc <- readJson input
    root <- case doc of
        Obj xs -> Right xs
        _ -> Left "Expected a JSON object"
    let source = render root
    tree <- either (const (Left "Configuration cannot be expressed in Flow syntax")) Right
        (parseFlow "-" source)
    bytes <- either (const (Left "Decoded workflow failed validation")) Right (encodeFlow [] tree)
    result <- readJson (decodeUtf8 (B.toStrict bytes))
    unless (canonical result == canonical doc)
        (Left "Unsupported configuration fields or values. Round trip would change JSON")
    pure source

quote :: Text -> Text
quote = decodeUtf8 . B.toStrict . A.encode

scalar :: Json -> Text
scalar (Str x) = quote x
scalar (Atom x) = x
scalar (Arr xs) = "[" <> T.intercalate ", " (map scalar xs) <> "]"
scalar (Obj _) = "{}"

fields :: Json -> Fields
fields (Obj xs) = xs
fields _ = []

nested :: Text -> Fields -> Fields
nested k xs = maybe [] fields (lookup k xs)

setting :: Int -> (Text,Json) -> [Text]
setting n (k,v) = case v of
    Obj xs -> (prefix <> ":") : concatMap (setting (n+4)) xs
    _ -> [prefix <> " " <> scalar v]
  where
    prefix = T.replicate n " " <> identifier k
    identifier x | not (T.null x) && T.all (\c -> isAlphaNum c || c == '_' || c == '$') x = x
                 | otherwise = quote x

render :: Fields -> Text
render root = T.unlines (concatMap (++ [""]) (filter (not . null) blocks))
  where
    infrastructure = ["experimental","opencode","git","mcp_servers","notify",
                      "matrica_board","locks","projects","sources"]
    reserved = ["statuses","terminal_statuses","scenarios"] ++ infrastructure
    general = filter (\(k,_) -> not (elem k reserved)) root
    section k xs = if null xs then [] else (k <> ":") : xs
    statuses = nested "statuses" root
    status (Str s) = maybe (quote s) id (lookup s [(v,alias k) | (k,Str v) <- statuses])
    status v = scalar v
    terminal = ["terminal: " <> T.intercalate ", " (map status xs) |
                Just (Arr xs) <- [lookup "terminal_statuses" root]]
    rules = [(k,fields v) | (k,v) <- nested "scenarios" root]
    defaults = [(k,v) | k <- ["retry","on_failure"], (_,fs):_ <- [rules],
                Just v <- [lookup k fs], all (\(_,xs) -> lookup k xs == Just v) rules]
    blocks = [section "settings" (concatMap (setting 4) general)]
        ++ [section k (concatMap (setting 4) xs) | (k,Obj xs) <- root, elem k infrastructure]
        ++ [section "statuses" ["    " <> k <> " = " <> scalar v | (k,v) <- statuses],
            terminal, section "defaults" ["    " <> k <> " " <> scalar v | (k,v) <- defaults]]
        ++ [section g (T.lines (T.intercalate "\n\n" [scenario r | r@(_,fs) <- rules, group fs == g]))
            | g <- nub [group fs | (_,fs) <- rules]]
        ++ [constants]
    group fs = case lookup "trigger_status" fs of
        Just v -> status v
        Nothing -> case lookup "type" (nested "trigger" fs) of
            Just (Str "schedule") -> "schedule"
            _ -> "after_merge"
    values k fs = [v | Just (Arr xs) <- [lookup k fs], v <- xs]
    labelText (Str s) | not (T.null s) && T.all (\c -> isAlphaNum c || elem c ("_/.-" :: String)) s = s
    labelText v = scalar v
    header fs = case lookup "next_status" fs of
        Just dest -> let labels = map labelText (values "required_labels" fs)
                               ++ map (("!" <>) . labelText) (values "without_labels" fs)
                     in " " <> T.intercalate " " (filter (not . T.null)
                          [T.intercalate " & " labels, "->", status dest])
        Nothing -> case lookup "every" (nested "schedule" (nested "trigger" fs)) of
            Just (Str interval) -> " every " <> interval
            _ -> ""
    prompts = [(k,v) | (k,fs) <- rules, Just (Str v) <- [lookup "prompt" fs]]
    promptName k = "PROMPT_" <> T.toUpper k <>
        (if length (filter (\(other,_) -> T.toUpper other == T.toUpper k) prompts) > 1
            then "_" <> T.pack (show (length (takeWhile ((/= k) . fst) prompts))) else "")
    constants = ["const " <> promptName k <> " = " <> quote v | (k,v) <- prompts]
    scenario (k,fs) = T.intercalate "\n" (docs ++ [title] ++ map ("        " <>) body)
      where
        docs = ["    ## " <> line | Just (Str v) <- [lookup "description" fs], line <- T.splitOn "\n" v]
        flag = if lookup "disable" fs == Just (Atom "true") then "disabled " else ""
        title = "    " <> flag <> k <> ":" <> header fs
        body = concatMap field fs
        field (f,v)
            | elem f ["description","disable","trigger","trigger_status","next_status",
                      "required_labels","without_labels"] || elem (f,v) defaults = []
            | f == "type" && v == Str "bridge" && lookup "agent" fs == Nothing = []
            | f == "prompt" = ["prompt $" <> promptName k]
            | elem f ["on_start","on_complete"] = [f <> " " <> pair a b | (a,b) <- fields v]
            | otherwise = [pair f v]
    pair k v = k <> " " <> case (k,v) of
        ("status",_) -> status v
        (_,Arr xs) -> T.intercalate ", " (map scalar xs)
        _ -> scalar v
