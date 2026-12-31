local logger = { warnings = {} }

function logger.warn(...)
    logger.warnings[#logger.warnings + 1] = { ... }
end

return logger
