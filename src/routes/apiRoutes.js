import { Router } from 'express';
import { handleLogin } from '../controllers/loginHandler.js';
import { handleGoogleLogin } from '../controllers/googleLoginHandler.js';
import { handleRegister } from '../controllers/registerHandler.js';
import { handleChangePassword } from '../controllers/changePasswordHandler.js';
import { handleAdminResetPassword } from '../controllers/adminResetPasswordHandler.js';
import hydrateRoutes from './hydrateRoutes.js';
import actionRoutes from './actionRoutes.js';
import dmlRoutes from './dmlRoutes.js';
import batchMapRoutes from './batchMapRoutes.js';
import shipmentsImportRoutes from './shipmentsImportRoutes.js';
import whatsNewRoutes from './whatsNewRoutes.js';

const router = Router();

router.post('/auth/login', handleLogin);
router.post('/auth/google', handleGoogleLogin);
router.post('/auth/register', handleRegister);
router.post('/auth/change-password', handleChangePassword);
router.post('/admin/reset-password', handleAdminResetPassword);
router.use(hydrateRoutes);
router.use(actionRoutes);
router.use(dmlRoutes);
router.use(batchMapRoutes);
router.use(shipmentsImportRoutes);
router.use(whatsNewRoutes);

export default router;
