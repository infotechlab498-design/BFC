namespace Bfc.Api.Errors;

public sealed class ApiErrorBody
{
    public bool Ok { get; init; }
    public ApiErrorDetail Error { get; init; } = new();
}

public sealed class ApiErrorDetail
{
    public string Code { get; init; } = "";
    public string Classification { get; init; } = "";
    public string Message { get; init; } = "";
}

public static class ApiError
{
    public static IResult Json(
        int statusCode,
        string code,
        string classification,
        string message
    ) => Results.Json(
        new ApiErrorBody
        {
            Ok = false,
            Error = new ApiErrorDetail
            {
                Code = code,
                Classification = classification,
                Message = message,
            },
        },
        statusCode: statusCode
    );

    public static object Body(string code, string classification, string message) => new
    {
        ok = false,
        error = new { code, classification, message },
    };
}
