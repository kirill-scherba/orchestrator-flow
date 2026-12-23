module Main where

import qualified Data.ByteString.Lazy.Char8 as B
import Data.Maybe (catMaybes)
import qualified Data.Text as Text
import qualified Data.Text.IO as T
import qualified Flow.Graph as G
import System.Directory (findExecutable)
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))
import Flow.Format (formatFlow)
import Flow.Decode (decodeFlow)
import Flow.Encode (encodeFlow, environmentNames)
import Flow.Parser (parseFlow)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import System.IO (hSetEncoding, stdin, stderr, stdout)
import Flow.Validate (renderIssue, validate)
import Outline (outline)
import System.Environment (getArgs, lookupEnv)
import System.Exit (die)

main :: IO ()
main = do
    setLocaleEncoding utf8
    hSetEncoding stdin utf8
    hSetEncoding stdout utf8
    hSetEncoding stderr utf8
    args <- getArgs
    case args of
        ["fmt", path] -> do
            input <- if path == "-" then T.getContents else T.readFile path
            either die T.putStr (formatFlow path input)
        ["graph", "--help"] -> putStrLn G.usage
        "graph":path:flags -> do
            (fmt,opt) <- either die pure (G.options flags)
            input <- if path == "-" then T.getContents else T.readFile path
            tree <- either die pure (parseFlow path input)
            case validate tree of
                [] -> pure ()
                issues -> die (unlines (map (renderIssue path input) issues))
            output <- either die pure (G.graph fmt opt tree)
            if fmt == G.Svg then renderSVG output else T.putStr output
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
        _ -> die "Usage: oflow (outline|check|encode|decode|graph|fmt) FILE|-"
  where
    readVariable k = fmap ((,) k . Text.pack) <$> lookupEnv (Text.unpack k)

renderSVG :: Text.Text -> IO ()
renderSVG source = do
    exe <- findExecutable "dot" >>= maybe (die "SVG requires Graphviz. Run make graph in the project.") pure
    (code,svg,err) <- readProcessWithExitCode exe ["-Tsvg"] (Text.unpack source)
    case code of
        ExitSuccess -> putStr svg
        _ -> die err
