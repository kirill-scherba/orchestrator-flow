module Main where

import qualified Data.ByteString.Lazy.Char8 as B
import Data.Maybe (catMaybes)
import qualified Data.Text as Text
import qualified Data.Text.IO as T
import Flow.Decode (decodeFlow)
import Flow.Encode (encodeFlow, environmentNames)
import Flow.Parser (parseFlow)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import System.IO (hSetEncoding, stdin, stderr)
import Flow.Validate (renderIssue, validate)
import Outline (outline)
import System.Environment (getArgs, lookupEnv)
import System.Exit (die)

main :: IO ()
main = do
    setLocaleEncoding utf8
    hSetEncoding stdin utf8
    hSetEncoding stderr utf8
    args <- getArgs
    case args of
        ["outline", "-"] -> interact outline
        ["outline", path] -> readFile path >>= putStr . outline
        ["decode", path] -> do
            input <- if path == "-" then T.getContents else T.readFile path
            either die T.putStr (decodeFlow input)
        [cmd, path] | cmd `elem` ["check","encode"] -> do
            input <- if path == "-" then T.getContents else T.readFile path
            tree <- either die pure (parseFlow path input)
            let report = die . unlines . map (renderIssue path input)
            if cmd == "check" then case validate tree of
                [] -> putStrLn "Workflow OK"
                issues -> report issues
            else do
                env <- catMaybes <$> traverse readVariable (environmentNames tree)
                either report B.putStrLn (encodeFlow env tree)
        _ -> die "Usage: oflow (outline|check|encode|decode) FILE|-"
  where
    readVariable k = fmap ((,) k . Text.pack) <$> lookupEnv (Text.unpack k)
