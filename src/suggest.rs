/// Returns the closest candidate to `needle` using Levenshtein edit distance.
pub fn closest<'a>(needle: &str, candidates: &'a [String]) -> Option<&'a str> {
    if needle.is_empty() || candidates.is_empty() {
        return None;
    }

    let mut best: Option<&'a str> = None;
    let mut best_score = usize::MAX;

    for candidate in candidates {
        let score = levenshtein(needle, candidate);
        if score < best_score {
            best_score = score;
            best = Some(candidate.as_str());
        }
    }

    let matched = best?;
    let len = needle.len();
    let threshold = if len <= 4 { 1 } else { (len / 3).max(2) };
    if best_score <= threshold {
        Some(matched)
    } else {
        None
    }
}

/// Computes Levenshtein edit distance over UTF-8 bytes.
pub fn levenshtein(a: &str, b: &str) -> usize {
    let a_bytes = a.as_bytes();
    let b_bytes = b.as_bytes();
    if a_bytes.is_empty() {
        return b_bytes.len();
    }
    if b_bytes.is_empty() {
        return a_bytes.len();
    }

    let mut previous: Vec<usize> = (0..=b_bytes.len()).collect();
    let mut current = vec![0usize; b_bytes.len() + 1];

    for (i, &ac) in a_bytes.iter().enumerate() {
        current[0] = i + 1;
        for (j, &bc) in b_bytes.iter().enumerate() {
            let cost = usize::from(ac != bc);
            let deletion = previous[j + 1] + 1;
            let insertion = current[j] + 1;
            let substitution = previous[j] + cost;
            current[j + 1] = deletion.min(insertion).min(substitution);
        }
        std::mem::swap(&mut previous, &mut current);
    }

    previous[b_bytes.len()]
}
