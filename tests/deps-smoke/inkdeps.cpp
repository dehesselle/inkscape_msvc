// The remaining libraries Inkscape requires, used through the same headers
// Inkscape includes: Boost (header-only parts and stacktrace with WinDbg),
// GSL, Little CMS, double-conversion, the Boehm GC and potrace.
#include <boost/algorithm/string.hpp>
#include <boost/asio/post.hpp>
#include <boost/asio/thread_pool.hpp>
#include <boost/bimap.hpp>
#include <boost/compute/detail/lru_cache.hpp>
#include <boost/container/small_vector.hpp>
#include <boost/core/demangle.hpp>
#include <boost/intrusive/list.hpp>
#include <boost/multi_index/hashed_index.hpp>
#include <boost/multi_index/sequenced_index.hpp>
#include <boost/multi_index_container.hpp>
#include <boost/numeric/interval.hpp>
#include <boost/operators.hpp>
#include <boost/ptr_container/ptr_vector.hpp>
#include <boost/spirit/home/x3.hpp>
#include <boost/stacktrace.hpp>

#include <gsl/gsl_errno.h>
#include <gsl/gsl_linalg.h>
#include <gsl/gsl_poly.h>
#include <gsl/gsl_version.h>

#include <lcms2.h>
#include <double-conversion/double-conversion.h>
#include <gc.h>
#include <potracelib.h>

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

static int failures = 0;
#define CHECK(cond, what) do { if (!(cond)) { std::cerr << "FAIL: " << what << "\n"; ++failures; } } while (0)

struct Point : boost::equality_comparable<Point>
{
    int x = 0, y = 0;
    friend bool operator==(Point const &a, Point const &b) { return a.x == b.x && a.y == b.y; }
};

struct Node : boost::intrusive::list_base_hook<>
{
    int value;
    explicit Node(int v) : value(v) {}
};

int main()
{
    std::cout << std::unitbuf;

    // --- Boost
    {
        std::string s = "Hello Inkscape";
        boost::algorithm::to_lower(s);
        CHECK(s == "hello inkscape", "boost::algorithm::to_lower");

        Point a, b;
        CHECK(!(a != b), "boost::operators");

        boost::container::small_vector<int, 4> sv{1, 2, 3, 4, 5};
        CHECK(sv.size() == 5, "small_vector");

        Node n1(1), n2(2);
        boost::intrusive::list<Node> list;
        list.push_back(n1);
        list.push_back(n2);
        CHECK(list.size() == 2 && list.back().value == 2, "intrusive::list");
        list.clear();

        namespace mi = boost::multi_index;
        mi::multi_index_container<std::string,
            mi::indexed_by<mi::sequenced<>, mi::hashed_unique<mi::identity<std::string>>>> mic;
        mic.push_back("rect");
        mic.push_back("circle");
        mic.push_back("rect");
        CHECK(mic.size() == 2, "multi_index_container");

        boost::bimap<int, std::string> bm;
        bm.insert({1, "one"});
        CHECK(bm.right.at("one") == 1, "bimap");

        boost::ptr_vector<std::string> pv;
        pv.push_back(new std::string("owned"));
        CHECK(pv[0] == "owned", "ptr_vector");

        boost::compute::detail::lru_cache<int, int> cache(2);
        cache.insert(1, 10);
        cache.insert(2, 20);
        cache.insert(3, 30);
        CHECK(!cache.get(1) && cache.get(3) && *cache.get(3) == 30, "compute::lru_cache");

        boost::numeric::interval<double> iv(1.0, 2.0);
        CHECK(boost::numeric::width(iv * 2.0) == 2.0, "numeric::interval");

        namespace x3 = boost::spirit::x3;
        std::string path = "12.5, -3e2";
        std::vector<double> numbers;
        auto first = path.begin();
        bool parsed = x3::phrase_parse(first, path.end(), x3::double_ % ',', x3::space, numbers);
        CHECK(parsed && numbers.size() == 2 && numbers[1] == -300.0, "spirit::x3");

        std::atomic<int> sum{0};
        boost::asio::thread_pool pool(4);
        for (int i = 1; i <= 100; ++i) boost::asio::post(pool, [&sum, i] { sum += i; });
        pool.join();
        CHECK(sum == 5050, "asio::thread_pool");

        CHECK(boost::core::demangle(typeid(Node).name()).find("Node") != std::string::npos, "core::demangle");

        // As in Inkscape's crash handler (src/inkscape.cpp).
        auto trace = boost::stacktrace::stacktrace();
        std::string text = boost::stacktrace::to_string(trace);
        std::cout << "stacktrace: " << trace.size() << " frames, first: " << trace[0] << "\n";
        CHECK(trace.size() > 2 && text.find("main") != std::string::npos, "stacktrace (WinDbg) resolves main");
        std::cout << "boost " << BOOST_LIB_VERSION << " ok\n";
    }

    // --- GSL
    {
        double x0, x1, x2;
        int n = gsl_poly_solve_cubic(-6.0, 11.0, -6.0, &x0, &x1, &x2);   // (x-1)(x-2)(x-3)
        CHECK(n == 3 && std::abs(x0 - 1) < 1e-9 && std::abs(x2 - 3) < 1e-9, "gsl_poly_solve_cubic");

        double a_data[] = { 4, 1, 1, 3 }, b_data[] = { 1, 2 };
        gsl_matrix_view m = gsl_matrix_view_array(a_data, 2, 2);
        gsl_vector_view b = gsl_vector_view_array(b_data, 2);
        gsl_vector *x = gsl_vector_alloc(2);
        gsl_permutation *p = gsl_permutation_alloc(2);
        int signum;
        gsl_linalg_LU_decomp(&m.matrix, p, &signum);
        CHECK(gsl_linalg_LU_solve(&m.matrix, p, &b.vector, x) == GSL_SUCCESS, "gsl_linalg_LU_solve");
        CHECK(std::abs(gsl_vector_get(x, 0) - 1.0 / 11) < 1e-9, "gsl LU result");
        gsl_permutation_free(p);
        gsl_vector_free(x);
        std::cout << "gsl " << GSL_VERSION << " ok\n";
    }

    // --- Little CMS: sRGB to Lab and back.
    {
        cmsHPROFILE srgb = cmsCreate_sRGBProfile();
        cmsHPROFILE lab = cmsCreateLab4Profile(nullptr);
        cmsHTRANSFORM to_lab = cmsCreateTransform(srgb, TYPE_RGB_8, lab, TYPE_Lab_DBL, INTENT_PERCEPTUAL, 0);
        unsigned char white[3] = { 255, 255, 255 };
        cmsCIELab out;
        CHECK(to_lab != nullptr, "cmsCreateTransform");
        cmsDoTransform(to_lab, white, &out, 1);
        CHECK(std::abs(out.L - 100.0) < 0.5, "sRGB white is L=100");
        cmsDeleteTransform(to_lab);
        cmsCloseProfile(lab);
        cmsCloseProfile(srgb);
        std::cout << "lcms " << cmsGetEncodedCMMversion() << " ok\n";
    }

    // --- double-conversion: shortest round-trip representation.
    {
        using namespace double_conversion;
        char buffer[64];
        StringBuilder builder(buffer, sizeof buffer);
        DoubleToStringConverter::EcmaScriptConverter().ToShortest(0.1 + 0.2, &builder);
        CHECK(std::strcmp(builder.Finalize(), "0.30000000000000004") == 0, "double-conversion ToShortest");
        std::cout << "double-conversion ok\n";
    }

    // --- Boehm GC, with the settings Inkscape uses.
    {
        GC_set_all_interior_pointers(1);
        GC_INIT();
        for (int i = 0; i < 100000; ++i) {
            void *p = GC_MALLOC(64);
            CHECK(p != nullptr, "GC_MALLOC");
            if (!p) break;
        }
        GC_gcollect();
        std::cout << "bdwgc " << GC_VERSION_MAJOR << "." << GC_VERSION_MINOR << " ok, heap "
                  << GC_get_heap_size() / 1024 << " KiB\n";
    }

    // --- potrace: trace a filled square.
    {
        const int w = 64, h = 64;
        const int dy = (w + 8 * sizeof(potrace_word) - 1) / (8 * sizeof(potrace_word));
        std::vector<potrace_word> map(dy * h, 0);
        for (int y = 16; y < 48; ++y)
            for (int x = 16; x < 48; ++x)
                map[y * dy + x / (8 * sizeof(potrace_word))] |=
                    potrace_word(1) << (8 * sizeof(potrace_word) - 1 - x % (8 * sizeof(potrace_word)));
        potrace_bitmap_t bm{ w, h, dy, map.data() };
        potrace_param_t *param = potrace_param_default();
        potrace_state_t *state = potrace_trace(param, &bm);
        CHECK(state && state->status == POTRACE_STATUS_OK && state->plist != nullptr, "potrace_trace");
        int paths = 0;
        for (potrace_path_t *pp = state ? state->plist : nullptr; pp; pp = pp->next) ++paths;
        CHECK(paths == 1, "potrace finds one path");
        std::cout << potrace_version() << " ok, " << paths << " path(s)\n";
        potrace_state_free(state);
        potrace_param_free(param);
    }

    if (failures) {
        std::cerr << failures << " check(s) failed\n";
        return 1;
    }
    std::cout << "all checks passed\n";
    return 0;
}
