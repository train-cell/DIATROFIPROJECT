import Foundation

/// Sanitizes, validates, and deterministically hydrates AI Coach responses
/// using the source-of-truth active Plan schema (50/50 Physics / AI boundary).
public enum AICoachResponseValidator {

    /// Ensures all LLM actions contain deterministic macros and water from the Plan,
    /// clamps negative values to zero, and guarantees non-empty Greek responses.
    public static func sanitizeAndHydrate(
        response: AICoachResponse,
        plan: Plan,
        templateKey: String
    ) -> AICoachResponse {
        var reply = response.replyGreek.trimmingCharacters(in: .whitespacesAndNewlines)
        if reply.isEmpty {
            reply = "Καταγράφηκε επιτυχώς στο διατροφικό σου πλάνο!"
        }

        let hydratedActions = response.suggestedActions.map { action -> AICoachLogAction in
            var a = action

            // 1. Clamping negative, NaN, and Infinite values
            if let k = a.kcal { a.kcal = (k.isNaN || k.isInfinite) ? 0.0 : max(0.0, k) }
            if let p = a.protein { a.protein = (p.isNaN || p.isInfinite) ? 0.0 : max(0.0, p) }
            if let c = a.carbs { a.carbs = (c.isNaN || c.isInfinite) ? 0.0 : max(0.0, c) }
            if let f = a.fat { a.fat = (f.isNaN || f.isInfinite) ? 0.0 : max(0.0, f) }
            if let w = a.waterMl { a.waterMl = (w.isNaN || w.isInfinite) ? 0.0 : max(0.0, w) }

            // 2. Deterministic Hydration from PlanItem / PlanOption if itemId is provided
            var matchedPlanItem = false
            if let itemId = a.itemId {
                let targetTemplate = plan.templates[templateKey]
                let matchedItem = targetTemplate?.items.first { $0.id == itemId }
                    ?? plan.templates.values.flatMap(\.items).first { $0.id == itemId }

                if let item = matchedItem {
                    matchedPlanItem = true

                    // Check if AI-supplied kcal exceeds plausibility bounds (> 3500 kcal)
                    let aiKcalImplausible: Bool = {
                        guard let k = a.kcal, k > 0 else { return false }
                        let check = FoodEstimateValidator.validate(
                            kcal: k,
                            protein: a.protein ?? 0,
                            carbs: a.carbs ?? 0,
                            fat: a.fat ?? 0
                        )
                        return !check.isValid
                    }()

                    // Try to resolve matching PlanOption first (exact or normalized ID)
                    if let optId = a.selectedOptionId {
                        let matchedOption = item.options?.first(where: {
                            $0.id == optId ||
                            $0.id.replacingOccurrences(of: "_opt_", with: "_") == optId ||
                            optId.replacingOccurrences(of: "tupper_", with: "tupper_opt_") == $0.id ||
                            optId.replacingOccurrences(of: "sw_", with: "sw_opt_") == $0.id
                        })

                        if let option = matchedOption {
                            if a.kcal == nil || a.kcal == 0 || aiKcalImplausible { a.kcal = option.kcal }
                            if a.protein == nil || a.protein == 0 || aiKcalImplausible { a.protein = option.protein }
                            if a.carbs == nil || a.carbs == 0 || aiKcalImplausible { a.carbs = option.carbs }
                            if a.fat == nil || a.fat == 0 || aiKcalImplausible { a.fat = option.fat }
                        }
                    }

                    // Fallback to PlanItem macros
                    if a.kcal == nil || a.kcal == 0 || aiKcalImplausible { a.kcal = item.kcal }
                    if a.protein == nil || a.protein == 0 || aiKcalImplausible { a.protein = item.protein }
                    if a.carbs == nil || a.carbs == 0 || aiKcalImplausible { a.carbs = item.carbs }
                    if a.fat == nil || a.fat == 0 || aiKcalImplausible { a.fat = item.fat }

                    // Hydrate water from PlanItem
                    if a.waterMl == nil, let itemWater = item.waterMl {
                        a.waterMl = itemWater
                    }
                }
            }

            // 3. Wire FoodEstimateValidator for plausibility & macro consistency on all food/meal actions
            if a.kind == .meal || (!matchedPlanItem && (a.kcal ?? 0) > 0) {
                let k = a.kcal ?? 0.0
                let p = a.protein ?? 0.0
                let c = a.carbs ?? 0.0
                let f = a.fat ?? 0.0
                let validation = FoodEstimateValidator.validate(kcal: k, protein: p, carbs: c, fat: f)
                switch validation {
                case .valid:
                    break
                case .invalid:
                    if k > FoodEstimateValidator.maxPlausibleMealCalories {
                        a.kcal = FoodEstimateValidator.maxPlausibleMealCalories
                        let warning = "⚠️ Περιορίστηκε στο μέγιστο όριο (\(Int(FoodEstimateValidator.maxPlausibleMealCalories)) kcal)"
                        a.notes = a.notes.map { "\($0) • \(warning)" } ?? warning
                    }
                case .warning:
                    // Only annotate custom estimates (not exact plan items) when macros deviate > 15%
                    if !matchedPlanItem {
                        let macroKcal = Int(round(4.0 * p + 4.0 * c + 9.0 * f))
                        let warning = "⚠️ Απόκλιση macros (~\(macroKcal) kcal)"
                        a.notes = a.notes.map { "\($0) • \(warning)" } ?? warning
                    }
                }
            }

            // Post-hydration clamp to guarantee safe non-negative, finite numbers
            if let k = a.kcal { a.kcal = (k.isNaN || k.isInfinite) ? 0.0 : max(0.0, k) }
            if let p = a.protein { a.protein = (p.isNaN || p.isInfinite) ? 0.0 : max(0.0, p) }
            if let c = a.carbs { a.carbs = (c.isNaN || c.isInfinite) ? 0.0 : max(0.0, c) }
            if let f = a.fat { a.fat = (f.isNaN || f.isInfinite) ? 0.0 : max(0.0, f) }
            if let w = a.waterMl { a.waterMl = (w.isNaN || w.isInfinite) ? 0.0 : max(0.0, w) }

            return a
        }

        return AICoachResponse(replyGreek: reply, suggestedActions: hydratedActions)
    }
}
