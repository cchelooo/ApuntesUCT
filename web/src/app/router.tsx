import { createBrowserRouter } from 'react-router-dom';
import {
  GuestOnly,
  RequireModerator,
  RequireSession,
} from '../application/auth/SessionRoutes';
import { MainLayout } from '../presentation/layouts/MainLayout';
import { AuthLayout } from '../presentation/layouts/AuthLayout';
import {
  HomePage,
  LoginPage,
  RegisterPage,
  ProfilePage,
  CatalogPage,
  SearchPage,
  LibraryPage,
  MaterialDetailRoute,
  NotFoundPage,
  MaterialUploadPage,
  ModerationPage,
} from '../presentation/pages';

export const router = createBrowserRouter([
  {
    path: '/',
    element: <MainLayout />,
    errorElement: <NotFoundPage />,
    children: [
      { index: true, element: <HomePage /> },

      { path: 'catalog', element: <CatalogPage /> },
      { path: 'search', element: <SearchPage /> },
      {
        element: <RequireSession />,
        children: [
          { path: 'profile', element: <ProfilePage /> },
          { path: 'library', element: <LibraryPage /> },
          { path: 'materials/upload', element: <MaterialUploadPage /> },
        ],
      },
      {
        element: <RequireSession />,
        children: [
          {
            element: <RequireModerator />,
            children: [
              { path: 'moderation', element: <ModerationPage /> },
              { path: 'moderation/:materialId', element: <ModerationPage /> },
            ],
          },
        ],
      },
      { path: 'material/:materialId', element: <MaterialDetailRoute /> },
      { path: '*', element: <NotFoundPage /> },
    ],
  },
  {
    element: <AuthLayout />,
    errorElement: <NotFoundPage />,
    children: [
      {
        element: <GuestOnly />,
        children: [
          { path: '/login', element: <LoginPage /> },
          { path: '/register', element: <RegisterPage /> },
        ],
      },
    ],
  },
]);
