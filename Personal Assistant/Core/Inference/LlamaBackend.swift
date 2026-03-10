//
//  LlamaBackend.swift
//  Personal Assistant
//
//  Runs one completion using the llama C API via LlamaSwift.
//

import Foundation
import LlamaSwift

/// Namespace for the llama C API completion; use static method to avoid name collision with instance methods.
enum LlamaBackend {
    /// Runs a single completion with the given GGUF model path and prompt.
    /// Loads model, creates context, tokenizes, runs decode loop, samples, detokenizes.
    static func runCompletion(modelPath: String, prompt: String) throws -> String {
    llama_backend_init()
    defer { llama_backend_free() }

    var mparams = llama_model_default_params()
    // Use CPU only to avoid Metal backend crash (threadgroup memory alignment in ggml-metal).
    mparams.n_gpu_layers = 0
    var cparams = llama_context_default_params()
    cparams.n_ctx = 2048
    cparams.n_batch = 512

    guard let model = llama_model_load_from_file(modelPath, mparams) else {
        throw InferenceError.modelLoadFailed("Could not load model at \(modelPath)")
    }
    defer { llama_model_free(model) }

    guard let ctx = llama_init_from_model(model, cparams) else {
        throw InferenceError.modelLoadFailed("Could not create context")
    }
    defer { llama_free(ctx) }

    let vocab = llama_model_get_vocab(model)
    let addBos = llama_vocab_get_add_bos(vocab)
    let eosToken = llama_vocab_eos(vocab)

    // Tokenize prompt
    let nMax = 4096
    var tokens = [llama_token](repeating: 0, count: nMax)
    let nTokens = prompt.withCString { cStr in
        llama_tokenize(vocab, cStr, Int32(prompt.utf8.count), &tokens, Int32(nMax), addBos, false)
    }
    guard nTokens > 0 else {
        throw InferenceError.completionFailed("Tokenization failed")
    }
    let tokenCount = Int(nTokens)

    // Sampler chain
    var sparams = llama_sampler_chain_default_params()
    guard let chain = llama_sampler_chain_init(sparams) else {
        throw InferenceError.completionFailed("Could not create sampler")
    }
    defer { llama_sampler_free(chain) }
    llama_sampler_chain_add(chain, llama_sampler_init_top_k(40))
    llama_sampler_chain_add(chain, llama_sampler_init_top_p(0.85, 1))
    // Lower temperature to reduce "self-dialogue" drift on smaller local models.
    llama_sampler_chain_add(chain, llama_sampler_init_temp(0.6))
    llama_sampler_chain_add(chain, llama_sampler_init_dist(0))
    _ = llama_set_sampler(ctx, 0, chain)

    let nBatch = Int(llama_n_batch(ctx))
    var pos: Int32 = 0
    var decoded = 0

    // Decode prompt in batches (batch API: token, pos, logits per token)
    while decoded < tokenCount {
        let batchSize = min(nBatch, tokenCount - decoded)
        tokens.withUnsafeBufferPointer { tokenBuf in
            var posArr = (0..<batchSize).map { pos + Int32($0) }
            var logitsArr = [Int8](repeating: 0, count: batchSize)
            logitsArr[batchSize - 1] = 1

            posArr.withUnsafeMutableBufferPointer { posPtr in
                logitsArr.withUnsafeMutableBufferPointer { logitsPtr in
                    var batch = llama_batch(
                        n_tokens: Int32(batchSize),
                        token: UnsafeMutablePointer(mutating: tokenBuf.baseAddress!.advanced(by: decoded)),
                        embd: nil,
                        pos: posPtr.baseAddress,
                        n_seq_id: nil,
                        seq_id: nil,
                        logits: logitsPtr.baseAddress
                    )
                    let result = llama_decode(ctx, batch)
                    if result != 0 {
                        // Continue; will surface later if generation fails
                    }
                }
            }
        }
        pos += Int32(batchSize)
        decoded += batchSize
    }

    // Generation loop
    var output: [llama_token] = []
    let maxNewTokens = 220
    var genPos = pos

    for _ in 0..<maxNewTokens {
        let token = llama_sampler_sample(chain, ctx, -1)
        if token == eosToken { break }
        output.append(token)
        llama_sampler_accept(chain, token)

        var oneToken = token
        var posVal = genPos
        var logit: Int8 = 1
        var batch = llama_batch(
            n_tokens: 1,
            token: &oneToken,
            embd: nil,
            pos: &posVal,
            n_seq_id: nil,
            seq_id: nil,
            logits: &logit
        )
        let result = llama_decode(ctx, batch)
        if result != 0 { break }
        genPos += 1
    }

    // Detokenize
    var result = ""
    for t in output {
        var buf = [CChar](repeating: 0, count: 256)
        let n = llama_token_to_piece(vocab, t, &buf, 256, 0, false)
        if n > 0 {
            buf.withUnsafeBufferPointer { ptr in
                if let s = String(cString: ptr.baseAddress!, encoding: .utf8) {
                    result += s
                }
            }
        }
    }

    return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
