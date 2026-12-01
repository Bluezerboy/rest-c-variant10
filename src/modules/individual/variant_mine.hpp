#pragma once
// ============================================================================
// ВАРИАНТ 10. Модуль дисконтирования и оценки будущей стоимости
//            (Future Value Processor).
//
// Тема: вычислительный компонент для сложных финансовых начислений.
//
// Вход:
//   present_value                (double) текущая сумма,        >= 100.0
//   annual_rate                  (double) годовая ставка, %,    0.1 ... 200.0
//   years                        (int)    срок, лет,            1 ... 50
//   compounding_periods_per_year (int)    частота капитализации: 1, 4 или 12
//
// Выход:
//   future_value             = PV * (1 + (r/100)/m)^(years*m)
//   total_compound_interest  = future_value - PV
//   inflation_adjusted_value = future_value / (1 + 0.05)^years
//
// Контрольный пример: PV=10000, r=8, years=3, m=12 ->
//   12702.37 / 2702.37 / 10972.79
//   (в задании указано 10972.84, но по формуле 12702.3705 / 1.05^3 = 10972.785,
//    т.е. 10972.79 — расхождение 0.05 в контракте варианта).
//
// ВАЖНО: имя namespace должно остаться TaskVariant — так работает task.hpp.
// ============================================================================

#include <string>
#include <vector>
#include <utility>
#include <cmath>
#include <cstdlib>
#include <cctype>
#include <sstream>
#include <iomanip>
#include "../../json.hpp"

namespace TaskVariant {

    // Ключ, по которому записи этого варианта отличаются в таблице works.
    inline constexpr const char* RESULT_KEY = "future_value";

    // Константы предметной области и технические ограничения.
    inline constexpr double INFLATION_RATE = 0.05;   // 5 % в год (по условию)
    inline constexpr double PV_MAX         = 1e12;   // техническое ограничение

    // ------------------------------------------------------------------------
    // Структура входных данных. Соответствует полям JSON-запроса.
    // ------------------------------------------------------------------------
    struct Input {
        double present_value = 0.0;                // текущая сумма
        double annual_rate = 0.0;                  // годовая ставка, %
        int    years = 0;                          // срок, лет
        int    compounding_periods_per_year = 0;   // 1, 4 или 12
        std::string parse_error;                   // ошибка разбора JSON ("" — нет)
    };

    // ------------------------------------------------------------------------
    // Структура выходных данных. Соответствует полям JSON-ответа.
    // ------------------------------------------------------------------------
    struct Output {
        double future_value = 0.0;               // будущая стоимость
        double total_compound_interest = 0.0;    // начисленные проценты
        double inflation_adjusted_value = 0.0;   // стоимость с учётом инфляции 5 %
    };

    // Округление до 0,01 (до копеек).
    inline double round2(double x) { return std::round(x * 100.0) / 100.0; }

    // ------------------------------------------------------------------------
    // Разбор JSON-тела запроса в Input.
    // Строгий разбор плоского JSON: каждое поле обязательно и должно быть
    // числом JSON (строки, null, true/false отклоняются).
    // ------------------------------------------------------------------------
    inline Input parse(const std::string& body) {
        Input in{};

        // 1) Тело должно быть JSON-объектом.
        size_t a = body.find_first_not_of(" \t\r\n");
        size_t b = body.find_last_not_of(" \t\r\n");
        if (a == std::string::npos || body[a] != '{' || body[b] != '}') {
            in.parse_error = "request body must be a JSON object";
            return in;
        }

        // 2) Чтение числового поля. Возвращает false и заполняет ошибку.
        auto get_num = [&](const std::string& key, double& out) -> bool {
            size_t p = body.find("\"" + key + "\"");
            if (p == std::string::npos) {
                in.parse_error = "missing field: " + key;
                return false;
            }
            p += key.size() + 2;
            while (p < body.size() && std::isspace((unsigned char)body[p])) ++p;
            if (p >= body.size() || body[p] != ':') {
                in.parse_error = "missing field: " + key;
                return false;
            }
            ++p;
            while (p < body.size() && std::isspace((unsigned char)body[p])) ++p;
            if (p >= body.size() ||
                !(std::isdigit((unsigned char)body[p]) || body[p] == '-')) {
                in.parse_error = key + " must be a number";
                return false;
            }
            const char* start = body.c_str() + p;
            char* end = nullptr;
            double v = std::strtod(start, &end);
            if (end == start || !std::isfinite(v)) {
                in.parse_error = key + " must be a number";
                return false;
            }
            size_t q = p + (size_t)(end - start);
            while (q < body.size() && std::isspace((unsigned char)body[q])) ++q;
            if (q >= body.size() || (body[q] != ',' && body[q] != '}')) {
                in.parse_error = key + " must be a number";
                return false;
            }
            out = v;
            return true;
        };

        // 3) Целое поле: число без дробной части.
        auto get_int = [&](const std::string& key, int& out) -> bool {
            double v = 0.0;
            if (!get_num(key, v)) return false;
            if (std::floor(v) != v || std::fabs(v) > 1e9) {
                in.parse_error = key + " must be an integer";
                return false;
            }
            out = (int)v;
            return true;
        };

        if (!get_num("present_value", in.present_value))              return in;
        if (!get_num("annual_rate", in.annual_rate))                  return in;
        if (!get_int("years", in.years))                              return in;
        if (!get_int("compounding_periods_per_year",
                     in.compounding_periods_per_year))                return in;
        return in;
    }

    // ------------------------------------------------------------------------
    // Проверка входных данных.
    // Возвращает "" если всё ок, иначе — текст ошибки.
    // ------------------------------------------------------------------------
    inline std::string validate(const Input& in) {
        if (!in.parse_error.empty())
            return in.parse_error;
        if (in.present_value < 100.0)
            return "present_value must be >= 100.0";
        if (in.present_value > PV_MAX)
            return "present_value must be <= 1e12";
        if (in.annual_rate < 0.1 || in.annual_rate > 200.0)
            return "annual_rate must be in [0.1, 200.0]";
        if (in.years < 1 || in.years > 50)
            return "years must be in [1, 50]";
        int m = in.compounding_periods_per_year;
        if (m != 1 && m != 4 && m != 12)
            return "compounding_periods_per_year must be 1, 4 or 12";
        return "";
    }

    // ------------------------------------------------------------------------
    // Основные расчёты по формулам варианта.
    // ------------------------------------------------------------------------
    inline Output calculate(const Input& in) {
        Output out{};
        const double m = in.compounding_periods_per_year;
        const double rate_per_period = (in.annual_rate / 100.0) / m;
        const double periods = in.years * m;

        double fv = in.present_value * std::pow(1.0 + rate_per_period, periods);
        double interest = fv - in.present_value;
        double real = fv / std::pow(1.0 + INFLATION_RATE, in.years);

        out.future_value             = round2(fv);
        out.total_compound_interest  = round2(interest);
        out.inflation_adjusted_value = round2(real);
        return out;
    }

    // ------------------------------------------------------------------------
    // Формирование JSON-ответа из Output.
    // Числа выводятся с двумя знаками после запятой (JObj::num даёт
    // только 6 значащих цифр: 12702.37 превратилось бы в 12702.4).
    // ------------------------------------------------------------------------
    inline std::string money(double v) {
        std::ostringstream ss;
        ss << std::fixed << std::setprecision(2) << v;
        return ss.str();
    }

    inline std::string to_json(const Output& out) {
        JObj o;
        o.raw("future_value",             money(out.future_value));
        o.raw("total_compound_interest",  money(out.total_compound_interest));
        o.raw("inflation_adjusted_value", money(out.inflation_adjusted_value));
        return o.str();
    }

    // ------------------------------------------------------------------------
    // Блок автотестов модуля (20 проверок).
    // ------------------------------------------------------------------------
    inline std::vector<std::pair<std::string, bool>> run_tests() {
        auto ok = [](const std::string& body) {
            return validate(parse(body)).empty();
        };
        auto err = [](const std::string& body) {
            return validate(parse(body));
        };
        auto calc = [](const std::string& body) {
            return calculate(parse(body));
        };
        auto eq = [](double a, double b) { return std::fabs(a - b) < 0.005; };

        const std::string ctrl =
            R"({"present_value":10000,"annual_rate":8,"years":3,"compounding_periods_per_year":12})";
        Output c = calc(ctrl);
        Output y = calc(R"({"present_value":1000,"annual_rate":10,"years":2,"compounding_periods_per_year":1})");
        Output q = calc(R"({"present_value":100,"annual_rate":0.1,"years":1,"compounding_periods_per_year":4})");
        Output mx = calc(R"({"present_value":1000000000000,"annual_rate":200,"years":50,"compounding_periods_per_year":12})");

        return {
            {"Control example: future_value = 12702.37",          eq(c.future_value, 12702.37)},
            {"Control example: total_compound_interest = 2702.37", eq(c.total_compound_interest, 2702.37)},
            {"Control example: inflation_adjusted_value = 10972.79", eq(c.inflation_adjusted_value, 10972.79)},
            {"Yearly m=1: 1000 at 10% for 2 years = 1210.00",     eq(y.future_value, 1210.00) && eq(y.inflation_adjusted_value, 1097.51)},
            {"Quarterly m=4: min values give 100.10",              eq(q.future_value, 100.10)},
            {"Boundary min values are valid",                      ok(R"({"present_value":100,"annual_rate":0.1,"years":1,"compounding_periods_per_year":1})")},
            {"Boundary max values are valid and finite",           ok(R"({"present_value":1000000000000,"annual_rate":200,"years":50,"compounding_periods_per_year":12})") && std::isfinite(mx.future_value)},
            {"present_value = 99.99 rejected",                     err(R"({"present_value":99.99,"annual_rate":8,"years":3,"compounding_periods_per_year":12})") == "present_value must be >= 100.0"},
            {"present_value negative rejected",                    !ok(R"({"present_value":-500,"annual_rate":8,"years":3,"compounding_periods_per_year":12})")},
            {"annual_rate = 0.09 rejected",                        err(R"({"present_value":10000,"annual_rate":0.09,"years":3,"compounding_periods_per_year":12})") == "annual_rate must be in [0.1, 200.0]"},
            {"annual_rate = 200.01 rejected",                      !ok(R"({"present_value":10000,"annual_rate":200.01,"years":3,"compounding_periods_per_year":12})")},
            {"years = 0 rejected",                                 err(R"({"present_value":10000,"annual_rate":8,"years":0,"compounding_periods_per_year":12})") == "years must be in [1, 50]"},
            {"years = 51 rejected",                                !ok(R"({"present_value":10000,"annual_rate":8,"years":51,"compounding_periods_per_year":12})")},
            {"years = 2.5 (not integer) rejected",                 err(R"({"present_value":10000,"annual_rate":8,"years":2.5,"compounding_periods_per_year":12})") == "years must be an integer"},
            {"compounding = 2 rejected (only 1, 4, 12)",           err(R"({"present_value":10000,"annual_rate":8,"years":3,"compounding_periods_per_year":2})") == "compounding_periods_per_year must be 1, 4 or 12"},
            {"Missing field years rejected",                       err(R"({"present_value":10000,"annual_rate":8,"compounding_periods_per_year":12})") == "missing field: years"},
            {"String value \"10000\" rejected",                    err(R"({"present_value":"10000","annual_rate":8,"years":3,"compounding_periods_per_year":12})") == "present_value must be a number"},
            {"null value rejected",                                !ok(R"({"present_value":10000,"annual_rate":null,"years":3,"compounding_periods_per_year":12})")},
            {"Body is not a JSON object rejected",                 err("[1,2,3]") == "request body must be a JSON object"},
            {"Empty body rejected",                                err("") == "request body must be a JSON object"},
        };
    }

} // namespace TaskVariant
