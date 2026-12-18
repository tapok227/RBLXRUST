--!strict
-- Типизированная обёртка над table.freeze: возвращает тот же тип T, а не read-only вариант
-- без индексатора с расширенными литералами. Поведение в рантайме то же (неглубокая заморозка).
-- Использование: Frozen.of({ ... } :: ExpectedType)

local Frozen = {}

function Frozen.of<T>(t: T): T
	return table.freeze(t :: any)
end

return Frozen
